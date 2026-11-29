"""Field spell policy/protocol simulation; German emulator acceptance remains separate."""
from contextlib import chdir
from pathlib import Path
import tempfile
import unittest

from test_live_monitor import LUA, LuaRuntime, put16
import test_healing


class SpellMenu:
    hp = test_healing.HealingTests.hp
    set_hp = test_healing.HealingTests.set_hp
    frame = test_healing.HealingTests.frame

    def __init__(self):
        base = test_healing.HealingTests()
        base.setUp()
        self.__dict__.update(base.__dict__)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.spells = load((LUA/'lufia_field_spells.lua').read_text(encoding='utf-8'))
        self.caster_xy = [0, 0]
        self.caster = 0
        self.spell_slot = 0
        self.wrong_caster = False
        self.wrong_mp_owner = False
        self.bad_cost = False
        self.flags = 0x40
        self.target_flags = 0
        self.direct_list = True
        self.command_columns = 3
        self.target_mode = 0x18
        self.all_marked = False
        self.group_r_works = True
        self.group_amount = 15
        self.group_marks_stay = False
        self.subset_mode = False  # 22.11. Nutzer/DE: R alle, B waehlt ab, A auf Markiertem zaubert, A auf Unmarkiertem einzeln
        self.serum_works = True
        self.marks = [0, 0, 0, 0]
        for i in range(4):
            self.set_mp(i, 40)
        self.learn(0, [0x19, 0x1A, 0x1D, 0x1E])
        self.ctx = self.lua.table_from({
            'read8': lambda a: self.b[a], 'observe': self.obs, 'frame': self.frame,
            'epoch': lambda: self.epoch, 'emit': lambda k, v: self.events.append((k, v)),
            'menu': self.module.menu,
        })
        # Aeltere Protokolltests pruefen Einzelziele; Gruppenheilung hat eigene Tests.
        self.controller = self.spells.new(self.ctx, self.lua.table_from({'group': False}))
        self.render_ram()

    def obs(self):
        return self.core.decode(lambda a: self.b[a])

    def learn(self, index, ids, offset=0):
        p = 0xBAD+self.ids[index]*0xBE+0x96
        self.b[p:p+36] = b'\xff'*36
        self.b[p+offset:p+offset+len(ids)] = bytes(ids)

    def set_mp(self, index, mp):
        p = 0xBAD+self.ids[index]*0xBE
        put16(self.b, p+0x13, mp)
        put16(self.b, p+0x27, max(mp, 40))

    def mp(self, index):
        p = 0xBAD+self.ids[index]*0xBE
        return int.from_bytes(self.b[p+0x13:p+0x15], 'little')

    def set_status(self, index, status):
        self.b[0xBAD+self.ids[index]*0xBE+0xF] = status

    def fallen(self, index):
        self.set_hp(index, 0)
        self.b[0xBAD+self.ids[index]*0xBE+0xF] = 4

    def render_ram(self):
        self.b[0x6A] = 0x83 if self.screen == 'field' else 0x82
        self.b[0x562] = 0 if self.screen == 'field' else 0x30
        dimensions = [(2, 4), (2, 2), (self.command_columns, 1), (0, 0), (2, 6), (2, 2)]
        for slot, (cols, rows) in enumerate(dimensions):
            self.b[0x14F1+slot], self.b[0x14F7+slot] = cols, rows
        for slot, xy in [(0, self.root_xy), (1, self.caster_xy), (2, [self.command, 0]),
                         (4, [self.spell_slot % 2, min(5, self.spell_slot//2)]), (5, self.target_xy)]:
            self.b[0x14D9+slot], self.b[0x14EB+slot] = xy
        put16(self.b, 0x14A9, {'field': 0, 'root': 5, 'caster': 6, 'commands': 7, 'spells': 9, 'target': 10}[self.screen])
        put16(self.b, 0x14AF, self.marked)
        put16(self.b, 0x14B3, 6)  # Deliberately stale; local cursor must authorize the target.
        self.b[0x14BF] = self.target_mode if self.screen == 'target' else 0
        self.b[0x9D1] = 2
        put16(self.b, 0x151B, (self.caster+1) % 4 if self.wrong_caster else self.caster)
        self.b[0xA03] = 2**((self.caster+1) % 4 if self.wrong_mp_owner else self.caster)
        put16(self.b, 0x2A, 0xBAD+self.ids[self.caster]*0xBE+0x96)
        self.b[0xA0B] = self.record
        self.b[0xB77+13] = (self.spells.spells[self.record].mp or 0) + int(self.bad_cost) if self.record else 0
        self.b[0xB77+9] = self.flags
        self.b[0x11E4:0x11E8] = (bytes([1, 1, 1, 1]) if self.all_marked else bytes(self.marks) if any(self.marks)
                                 else bytes([self.target_flags, 0, 0, 0]))

    def apply(self):
        if self.effect == 'none':
            return
        if self.all_marked:
            for index in range(4):
                p = 0xBAD+self.ids[index]*0xBE
                max_hp = int.from_bytes(self.b[p+0x25:p+0x27], 'little')
                if self.hp(index) > 0:
                    self.set_hp(index, min(max_hp, self.hp(index)+self.group_amount))
            self.set_mp(self.caster, self.mp(self.caster)-self.spells.spells[self.record].mp)
            self.all_marked = False
            if self.group_marks_stay:  # DE 19.11.: Marken bleiben nach dem Gruppenzauber stehen
                self.marks = [1, 1, 1, 1]
            return
        index = self.target_xy[0]+2*self.target_xy[1]
        if self.record == 0x1C:
            if self.serum_works:
                self.b[0xBAD+self.ids[index]*0xBE+0xF] &= ~1
            self.set_mp(self.caster, self.mp(self.caster)-2)
            return
        if self.effect == 'wrong_character':
            index = (index+1) % 4
        p = 0xBAD+self.ids[index]*0xBE
        max_hp = int.from_bytes(self.b[p+0x25:p+0x27], 'little')
        if self.record in (0x1D, 0x1E) and self.hp(index) == 0:
            self.b[p+0xF] &= ~4
        self.set_hp(index, min(max_hp, self.hp(index)+self.heal_amount))
        cost = self.spells.spells[self.record].mp
        self.set_mp(self.caster, self.mp(self.caster)-cost*(2 if self.effect == 'double_consumption' else 1))
        if self.effect == 'inventory_change':
            put16(self.b, 0xA8D, (9 << 9) | 2)

    def action(self, key):
        self.inputs.append((self.screen, key))
        if key == 'X' and self.screen == 'field' and self.menu_opens:
            self.screen = 'root'
        elif key == 'R' and self.screen == 'target' and self.group_r_works and self.subset_mode:
            self.marks = [1, 1, 1, 1]
        elif key == 'R' and self.screen == 'target' and self.group_r_works:
            self.all_marked = True
        elif key == 'B' and self.screen == 'target' and self.subset_mode and any(self.marks):
            self.marks[self.target_xy[0]+2*self.target_xy[1]] = 0
        elif key == 'B':
            if self.screen == 'target':
                self.all_marked = False
                self.marks = [0, 0, 0, 0]
                self.screen = 'spells'
            elif self.screen == 'spells':
                if self.marked != 255:
                    self.marked = 255
                else:
                    self.screen = 'commands'
            elif self.screen == 'commands':
                self.screen = 'root'
            elif self.screen == 'caster':
                self.screen = 'root'
            elif self.screen == 'root':
                self.screen = 'field'
        elif key == 'A':
            if self.screen == 'root':
                if self.root_xy != [0, 1]:
                    raise AssertionError('wrong main spell command')
                self.screen = 'caster'
            elif self.screen == 'caster':
                self.caster = self.caster_xy[0]+2*self.caster_xy[1]
                self.screen = 'spells' if self.direct_list else 'commands'
                self.marked = 255
            elif self.screen == 'commands':
                if self.command != 0:
                    raise AssertionError('confirmed spell SORT')
                self.screen = 'spells'
                self.marked = 255
            elif self.screen == 'spells':
                if self.marked == 255:
                    self.marked = 2*self.spell_slot
                else:
                    self.record = self.b[0xBAD+self.ids[self.caster]*0xBE+0x96+self.marked//2]
                    self.screen = 'target'
            elif self.screen == 'target' and self.subset_mode and not self.all_marked:
                index = self.target_xy[0]+2*self.target_xy[1]
                if not self.marks[index]:
                    self.apply()                     # DE: A auf Unmarkiertem wirkt sofort einzeln
                else:
                    for i in range(4):
                        if self.marks[i]:
                            p = 0xBAD+self.ids[i]*0xBE
                            max_hp = int.from_bytes(self.b[p+0x25:p+0x27], 'little')
                            self.set_hp(i, min(max_hp, self.hp(i)+self.heal_amount))
                    self.set_mp(self.caster, self.mp(self.caster)-self.spells.spells[self.record].mp)
                    self.marks = [0, 0, 0, 0]
            elif self.screen == 'target':
                if self.delay_effect:
                    self.pending = (self.frames+self.delay_effect, self.apply)
                else:
                    self.apply()
        elif not self.ignore_directions:
            dx = 1 if key == 'Right' else -1 if key == 'Left' else 0
            dy = 1 if key == 'Down' else -1 if key == 'Up' else 0
            if self.screen == 'root':
                self.root_xy = [min(1, max(0, self.root_xy[0]+dx)), min(3, max(0, self.root_xy[1]+dy))]
            elif self.screen == 'caster':
                self.caster_xy = [min(1, max(0, self.caster_xy[0]+dx)), min(1, max(0, self.caster_xy[1]+dy))]
            elif self.screen == 'commands':
                self.command = min(2, max(0, self.command+dx))
            elif self.screen == 'spells':
                col = min(1, max(0, self.spell_slot % 2+dx))
                row = min(17, max(0, self.spell_slot//2+dy))
                self.spell_slot = 2*row+col
            elif self.screen == 'target':
                self.target_xy = [min(1, max(0, self.target_xy[0]+dx)), min(1, max(0, self.target_xy[1]+dy))]


@unittest.skipUnless(LuaRuntime, 'lupa required')
class FieldSpellTests(unittest.TestCase):
    def setUp(self):
        self.s = SpellMenu()

    def test_strong_heals_with_three_mp_and_preserves_items(self):
        s = self.s
        before = dict(s.obs().inventory.items())
        outcome, used = s.controller.run()
        self.assertEqual(outcome, 'healed')
        self.assertGreater(used, 0)
        self.assertEqual(40-s.mp(0), 3*used)
        self.assertEqual(dict(s.obs().inventory.items()), before)
        self.assertEqual(s.screen, 'field')
        self.assertTrue(all('spell=19' in d for k, d in s.events if k == 'heal_use'))

    def test_rally_revives_before_healing_and_is_not_used_on_living(self):
        s = self.s
        s.fallen(1)
        self.assertEqual(s.spells.plan(s.obs()).spell, 0x1D)
        self.assertEqual(s.controller.run()[0], 'healed')
        uses = [(k, d) for k, d in s.events if k in ('heal_use', 'revive_use')]
        self.assertEqual(uses[0][0], 'revive_use')
        self.assertIn('spell=1D;', uses[0][1])
        self.assertGreater(s.hp(1), 0)
        self.assertFalse(s.b[0xBAD+s.ids[1]*0xBE+0xF] & 4)
        self.assertTrue(all('spell=1D;' not in d for k, d in uses if k == 'heal_use'))

    def test_rally_heals_when_it_is_the_only_healing_spell(self):
        # 19.11. Nutzer: Etage 36 nur Helfer gefunden -> trotzdem heilen (MP sind nicht so rar).
        s = self.s
        s.learn(0, [0x1D])
        s.set_mp(0, 40)
        s.set_hp(1, 10)                       # dringend
        p = s.spells.plan(s.obs())
        self.assertEqual(p.spell, 0x1D)
        self.assertFalse(p.revive)
        s.set_mp(0, 9)                        # unter 10 MP: kein Helfer
        self.assertIsNone(s.spells.plan(s.obs())[0])

    def test_rally_tops_off_only_without_other_affordable_heal(self):
        # 20.11. Nutzer: Helfer auch bei ~70-90 % nutzen, aber nur ohne anderen Heilzauber.
        s = self.s
        s.learn(0, [0x1D])
        s.set_mp(0, 66)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, int(mx * 0.7))        # 70 %, nicht dringend
        top = s.lua.table_from({'top_off': True})
        self.assertEqual(s.spells.plan(s.obs(), top).spell, 0x1D)
        s.learn(0, [0x19, 0x1D])              # Strong bezahlbar -> Strong statt Helfer
        self.assertEqual(s.spells.plan(s.obs(), top).spell, 0x19)
        s.learn(0, [0x1D])
        off = s.lua.table_from({'top_off': True, 'rally_top_off': False})
        self.assertIsNone(s.spells.plan(s.obs(), off)[0])        # abschaltbar
        s.set_mp(0, 15)                       # 10 MP Reserve fuer Belebung bleibt
        self.assertIsNone(s.spells.plan(s.obs(), top)[0])

    def test_floor_threshold_skips_fit_members(self):
        # 25.11. Nutzer: auf ungefaehrlichen Etagen keinen fitten Charakter fuer 16 MP vollheilen.
        s = self.s
        s.learn(0, [0x1B])                          # nur Champion
        s.set_mp(0, 120)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(2, int(MAX_HP[2]*0.9))             # 90 %: fit
        low = s.lua.table_from({'top_off': True, 'top_off_below': 0.5})
        self.assertIsNone(s.spells.plan(s.obs(), low)[0])
        full = s.lua.table_from({'top_off': True, 'top_off_below': 0.95})
        # 27.11. Nutzer: 16 MP Champion lohnt nicht fuer 10 % bei einer Figur.
        self.assertIsNone(s.spells.plan(s.obs(), full)[0])
        s.set_hp(2, int(MAX_HP[2]*0.45))            # unter 50 %: auch flach heilen
        p = s.spells.plan(s.obs(), low)
        self.assertEqual(p.spell, 0x1B)
        self.assertTrue(p.group)                    # 27.11. Nutzer: Champion immer auf alle

    def test_forced_full_heal_before_unavoidable_fight(self):
        # 28.11. Nutzer: kein Wegkommen nach Flucht -> vor dem Kampf voll heilen (auch kleine Wunden).
        s = self.s
        s.learn(0, [0x1B])
        s.set_mp(0, 120)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(2, int(MAX_HP[2]*0.9))
        normal = s.lua.table_from({'top_off': True, 'top_off_below': 0.95})
        self.assertIsNone(s.spells.plan(s.obs(), normal)[0])
        forced = s.lua.table_from({'top_off': True, 'top_off_below': 1.01, 'skip_above': 1.01, 'champion_topoff_min': 0})
        p = s.spells.plan(s.obs(), forced)
        self.assertEqual(p.spell, 0x1B)
        self.assertTrue(p.group)

    def test_champion_always_targets_all(self):
        s = self.s
        s.learn(0, [0x1B])
        s.set_mp(0, 120)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(1, int(MAX_HP[1]*0.3))             # dringend: nur einer verletzt
        p = s.spells.plan(s.obs(), s.lua.table_from({}))
        self.assertEqual(p.spell, 0x1B)
        self.assertTrue(p.group)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, int(mx*0.7))                # Nachheilen: zusammen 30 % fehlen
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True, 'top_off_below': 0.95}))
        self.assertEqual(p.spell, 0x1B)
        self.assertTrue(p.group)

    def test_battle_reserve_only_after_mp_items_are_used_up(self):
        # 22.11. Nutzer: 8 MP fuer Staerker im Kampf zurueckhalten, aber erst ohne MP-Items.
        s = self.s
        s.learn(0, [0x1A])
        s.set_mp(0, 15)                       # 8 fuer Staerker + 7: unter Kosten+Reserve (16)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, int(mx * 0.8))        # 80 %: Auffuellen, nicht dringend
        top = s.lua.table_from({'top_off': True})
        self.assertIsNone(s.spells.plan(s.obs(), top)[0])
        put16(s.b, 0x0A8D+2*40, 6 + 512*1)    # ein Zaubertrank im Beutel -> keine Reserve
        self.assertEqual(s.spells.plan(s.obs(), top).spell, 0x1A)
        put16(s.b, 0x0A8D+2*40, 0)
        s.set_hp(1, 5)                        # kritisch -> Reserve faellt weg
        self.assertEqual(s.spells.plan(s.obs(), top).spell, 0x1A)

    def test_no_rally_top_off_while_champion_is_affordable(self):
        # 29.11. Nutzer: 2x Helfer = 20 MP, Champion 16 MP fuer alle -> beim Nachheilen kein Helfer.
        s = self.s
        s.learn(0, [0x1B, 0x1D])
        s.set_mp(0, 120)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(1, int(MAX_HP[1]*0.8))                 # kleine Wunde: Champion lohnt nicht
        top = s.lua.table_from({'top_off': True, 'top_off_below': 0.95})
        self.assertIsNone(s.spells.plan(s.obs(), top)[0])
        s.set_mp(0, 12)                                  # Champion nicht bezahlbar -> Helfer erlaubt
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True, 'top_off_below': 0.95, 'rally_reserve': 0, 'battle_reserve': False}))
        self.assertEqual(p.spell, 0x1D)

    def test_rally_is_only_a_fallback_behind_strong(self):
        s = self.s
        s.learn(0, [0x19, 0x1D])
        s.set_mp(0, 40)
        s.set_hp(1, 10)
        self.assertEqual(s.spells.plan(s.obs()).spell, 0x19)
        s.set_mp(0, 21)                       # Strong (3) still affordable with reserve
        self.assertEqual(s.spells.plan(s.obs()).spell, 0x19)

    def test_rally_group_estimate_splits_amount(self):
        self.assertEqual(self.s.spells.group_estimate(None, 0, 0x1D, 0.5, 4)[0], 25)
        self.assertEqual(self.s.spells.group_estimate(None, 0, 0x1D, 0.5, 2)[0], 50)

    def test_valor_can_revive_when_rally_is_unknown(self):
        s = self.s
        s.learn(0, [0x1E])
        s.set_mp(0, 30)
        s.fallen(2)
        self.assertEqual(s.controller.run(), ('healed', 1))
        self.assertEqual(s.mp(0), 0)
        self.assertGreater(s.hp(2), 0)

    def test_valor_heals_living_target_when_cheaper_spells_are_unknown(self):
        s = self.s;s.learn(0, [0x1E])
        self.assertEqual(s.controller.run(), ('healed', 1))
        self.assertEqual(s.mp(0), 10)
        self.assertTrue(any(k == 'heal_use' and 'spell=1E;' in d for k, d in s.events))

    def test_self_healing_uses_correct_mp_owner(self):
        s = self.s;s.set_hp(0, 1)
        self.assertEqual(s.spells.plan(s.obs()).target, 0)
        self.assertEqual(s.controller.run()[0], 'healed')
        self.assertGreater(s.hp(0), 1)

    def test_invalid_mp_data_or_unknown_caster_status_prevents_cast(self):
        s = self.s
        put16(s.b, 0xBAD+0x27, 2)
        self.assertEqual(s.controller.run(), ('skipped', 'invalid_party'))
        s.set_mp(0, 40);s.b[0xBAD+0xF] = 1
        self.assertEqual(s.controller.run()[0], 'skipped')
        self.assertEqual(s.inputs, [])

    def test_no_cast_from_dead_caster_or_with_insufficient_mp(self):
        for dead in (False, True):
            with self.subTest(dead=dead):
                s = SpellMenu()
                if dead:
                    s.fallen(0)
                else:
                    s.set_mp(0, 2)
                self.assertEqual(s.controller.run()[0], 'skipped')
                self.assertEqual(s.inputs, [])

    def test_stronger_and_champion_are_fallbacks_before_valor(self):
        for ids, expected in [([0x1A, 0x1E], 0x1A), ([0x1B, 0x1E], 0x1B)]:
            s = SpellMenu()
            s.learn(0, ids)
            self.assertEqual(s.spells.plan(s.obs()).spell, expected)

    def test_rally_reserve_is_kept_unless_member_is_critical(self):
        s = self.s
        s.set_mp(0, 12)
        self.assertIsNone(s.spells.plan(s.obs())[0])
        s.set_hp(1, 1)
        self.assertEqual(s.spells.plan(s.obs()).spell, 0x19)

    def test_switches_to_another_living_caster_when_mp_runs_out(self):
        s = self.s
        s.learn(0, [0x19]);s.set_mp(0, 6)   # 22.11.: 3 fuer Strong + 3 Kampfreserve (keine MP-Items)
        s.learn(2, [0x19]);s.set_mp(2, 30)
        self.assertEqual(s.controller.run()[0], 'healed')
        casters = [d for k, d in s.events if k == 'heal_use']
        self.assertIn('caster=0;', casters[0])
        self.assertTrue(any('caster=1;' in d for d in casters[1:]))

    def test_seek_handles_second_column_scroll_and_command_menu(self):
        s = self.s
        s.learn(0, [0x19], offset=31)
        s.spell_slot = 2
        s.direct_list = False
        s.root_xy = [1, 3]
        s.command = 2
        self.assertEqual(s.controller.run()[0], 'healed')
        self.assertEqual(s.spell_slot, 31)
        self.assertEqual(s.screen, 'field')

    def test_two_command_spell_menu_confirms_only_use(self):
        s = self.s;s.command_columns = 2;s.command = 1;s.direct_list = False
        self.assertEqual(s.controller.run()[0], 'healed')
        self.assertEqual(s.screen, 'field')

    def test_loaded_mp_cost_flags_caster_and_target_marks_must_agree(self):
        for attr, value in [('bad_cost', True), ('flags', 0), ('wrong_caster', True),
                            ('wrong_mp_owner', True), ('target_flags', 1), ('target_mode', 2)]:
            with self.subTest(attr=attr):
                s = SpellMenu();setattr(s, attr, value)
                outcome, detail = s.controller.run()
                self.assertEqual(outcome, 'fault', detail)
                self.assertNotIn(('target', 'A'), s.inputs)
                self.assertEqual(s.mp(0), 40)

    def test_missing_effect_wrong_consumption_and_inventory_change_stop(self):
        for effect, message in [('none', 'spell_effect_not_observed'),
                                ('double_consumption', 'spell_wrong_mp_consumption'),
                                ('inventory_change', 'spell_inventory_changed')]:
            with self.subTest(effect=effect):
                s = SpellMenu();s.effect = effect
                outcome, detail = s.controller.run()
                self.assertEqual(outcome, 'fault')
                self.assertIn(message, detail)
                self.assertEqual(s.inputs.count(('target', 'A')), 1)

    def test_wrong_target_does_not_count_as_success(self):
        s = self.s;s.effect = 'wrong_character'
        outcome, detail = s.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('spell_effect_not_observed', detail)
        self.assertFalse(any(k == 'heal_use' for k, _ in s.events))

    def test_waits_for_delayed_effect_before_next_cast(self):
        s = self.s;s.delay_effect = 110
        self.assertEqual(s.controller.run()[0], 'healed')
        self.assertEqual(s.screen, 'field')

    def test_battle_or_takeover_prevents_followup_inputs(self):
        for reason in ('battle_interrupted', 'manual_takeover'):
            s = SpellMenu()
            def interrupt():
                if reason == 'battle_interrupted':
                    s.b[0xA13] = 255
                else:
                    s.epoch += 1
            s.on_frame = interrupt
            self.assertEqual(s.controller.run(), ('fault', reason))
            self.assertEqual(s.inputs, [])

    def test_entry_uses_spells_before_consumables_and_returns_to_decision(self):
        s = self.s
        s.b[0x4000+97] = 0
        for address in (0x6BA, 0x1E6A9):
            s.b[address] = 10
        for address in (0x6E2, 0x1E6AA):
            s.b[address] = 11
        s.b[0x1E6AB], s.b[0x1E6AC] = 15, 11
        s.b[0x4000+11*96+10] = 1
        for x in range(6, 20):
            s.b[0x4000+10*96+x] = 0x30
        pad = s.lua.table()
        def set_pad(buttons, port):
            nonlocal pad
            pad = buttons
        s.lua.globals().memory = s.lua.table_from({'read_u8': lambda a, d: s.b[a]})
        s.lua.globals().joypad = s.lua.table_from({'set': set_pad})
        s.lua.globals().emu = s.lua.table_from({'framecount': lambda: s.frames, 'frameadvance': lambda: s.frame(pad)})
        s.lua.globals().console = s.lua.table_from({'log': lambda msg: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        for old, new in [('TARGET_FLOOR = 99,', 'TARGET_FLOOR = 1,'),
                         ('LOOT_TARGET_FLOOR = false,', 'LOOT_TARGET_FLOOR = true,'),
                         ('AUTO_EQUIP = true,', 'AUTO_EQUIP = false,'),
                         ('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,'),
                         ('RUN_RECORD = true,', 'RUN_RECORD = false,')]:
            script = script.replace(old, new)
        with tempfile.TemporaryDirectory() as td:
            script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", 'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
            with chdir(LUA):
                state = s.lua.eval("function(s) return assert(load(s,'main'))() end")(script+'\nreturn state')
        self.assertTrue(state.goal_complete)
        self.assertEqual(s.screen, 'field')
        self.assertEqual(dict(s.obs().inventory.items()), {2: 10})
        self.assertLess(s.mp(0), 40)
        self.assertEqual(dict(pad.items()), {})


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BattleWaitTests(unittest.TestCase):
    def test_actual_entry_wait_exits_on_marker_end_and_keeps_full_active_wait(self):
        for end, expected in [(0, 0), (7, 7), (500, 180)]:
            lua = LuaRuntime(unpack_returned_tuples=True)
            frames = 0
            def advance():
                nonlocal frames
                frames += 1
            lua.globals().memory = lua.table_from({'read_u8': lambda a, domain: 255 if a == 0xA13 and frames < end else 0})
            lua.globals().joypad = lua.table_from({'set': lambda buttons, port: self.assertEqual(dict(buttons.items()), {})})
            lua.globals().emu = lua.table_from({'frameadvance': advance})
            script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
            prefix = script.split('local function hold(buttons,n)', 1)[0]
            prefix = prefix.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
            wait = lua.eval("function(s) return assert(load(s,'main'))() end")(prefix+'\nreturn wait_battle')
            wait(180)
            self.assertEqual(frames, expected)


MAX_HP = [62, 102, 45, 81]


@unittest.skipUnless(LuaRuntime, 'lupa required')
class FullHealTests(unittest.TestCase):
    """15.11.: ab Etage 20 nach jedem Kampf voll heilen (Strategie, Nutzerwunsch)."""

    def setUp(self):
        self.s = SpellMenu()
        for i, mx in enumerate(MAX_HP):
            self.s.set_hp(i, mx)
        self.s.set_hp(1, 90)  # 88 %: normale Schwellen heilen hier nicht
        self.s.render_ram()
        self.top = self.s.lua.table_from({'top_off': True})

    def test_normal_thresholds_leave_light_wounds(self):
        self.assertEqual(self.s.spells.plan(self.s.obs())[1], 'healthy')

    def test_top_off_heals_everyone_to_full(self):
        s = self.s
        p = s.spells.plan(s.obs(), self.top)
        self.assertEqual((p.spell, p.target, p.top_off), (0x19, 1, True))
        s.set_hp(3, 70)
        ctl = s.spells.new(s.ctx, self.top)
        outcome, used = ctl.run()
        self.assertEqual(outcome, 'healed')
        self.assertEqual([s.hp(i) for i in range(4)], MAX_HP)
        self.assertEqual(s.mp(0), 40-3*used)
        self.assertTrue(all('top_off=1' in d for k, d in s.events if k == 'spell_start'))
        self.assertEqual(s.spells.plan(s.obs(), self.top)[1], 'healthy')

    def test_top_off_never_uses_valor_but_urgent_healing_still_may(self):
        s = self.s
        s.learn(0, [0x1E])
        # Kein erlaubter Zauber: kein Bedarf melden (sonst wuerde ein MP-Item nutzlos verbraucht).
        self.assertEqual(s.spells.plan(s.obs(), self.top)[1], 'healthy')
        s.set_hp(1, 10)
        self.assertEqual(s.spells.plan(s.obs(), self.top).spell, 0x1E)

    def test_top_off_keeps_rally_reserve(self):
        s = self.s
        s.set_mp(0, 12)  # Strong 3 + Reserve 10 > 12
        self.assertEqual(s.spells.plan(s.obs(), self.top)[1], 'no_affordable_healing_spell')

    def test_mp_item_for_top_off_only_when_mp_really_empty(self):
        s = self.s
        need = s.spells.mp_need
        s.set_mp(0, 12)
        self.assertIsNone(need(s.obs(), self.top))   # MP reicht ohne Reserve: Item sparen
        s.set_mp(0, 2)
        self.assertEqual(need(s.obs(), self.top), 'healing')
        self.assertIsNone(need(s.obs()))             # ohne Vollheilen kein Bedarf
        s.set_hp(1, 10)
        self.assertEqual(need(s.obs()), 'healing')   # dringend: wie bisher

    def test_mp_need_keeps_revival_priority(self):
        s = self.s
        s.set_mp(0, 5)
        s.fallen(2)
        self.assertEqual(s.spells.mp_need(s.obs(), self.top), 'revival')
        self.assertEqual(s.spells.mp_need(s.obs()), 'revival')


@unittest.skipUnless(LuaRuntime, 'lupa required')
class SmartHealTests(unittest.TestCase):
    """15.11.: effizienteste Einzelheilung mit im Lauf gemessenen Heilmengen."""

    def setUp(self):
        self.s = SpellMenu()
        for i, mx in enumerate(MAX_HP):
            self.s.set_hp(i, mx)
        self.amounts = self.s.lua.table_from({})
        self.top = self.s.lua.table_from({'top_off': True, 'amounts': self.amounts})

    def plan(self):
        return self.s.spells.plan(self.s.obs(), self.top)

    def test_user_example_skips_tiny_wound_and_heals_big_ones(self):
        s = self.s
        s.set_hp(0, 60)   # Maxim: 2 von 62 fehlen -> kein Zauber
        s.set_hp(2, 10)   # Guy: 35 fehlen
        s.set_hp(3, 30)   # Artea: 51 fehlen
        self.top.group = False  # Einzelziel-Regel; Gruppenheilung siehe GroupHealTests
        ctl = s.spells.new(s.ctx, self.top)
        self.assertEqual(ctl.run()[0], 'healed')
        targets = [d.split('id=')[1].split(';')[0] for k, d in s.events if k == 'heal_use']
        self.assertNotIn(str(s.ids[0]), targets)
        self.assertEqual(s.hp(0), 60)
        self.assertEqual([s.hp(2), s.hp(3)], [MAX_HP[2], MAX_HP[3]])

    def test_near_full_target_still_healed_when_spell_mostly_used(self):
        s = self.s
        s.set_hp(1, 102-30)  # 72 von 102 = 71 % -> unter 95 % immer heilen
        self.assertEqual(self.plan().target, 1)
        s.set_hp(1, 102-4)   # 96 %, 4 fehlen, Strong ~40 -> lohnt nicht
        self.assertEqual(self.plan()[1], 'healthy')
        self.s.spells.learn(self.amounts, s.ids[0], 0x19, 6, False)  # gemessen: 6 KP
        self.assertEqual(self.plan().target, 1)  # 4 von 6 genutzt -> lohnt

    def test_measured_amounts_pick_cheapest_mp_per_hp(self):
        s = self.s
        s.learn(0, [0x19, 0x1A])
        s.set_hp(1, 2)  # 100 fehlen
        learn = s.spells.learn
        learn(self.amounts, s.ids[0], 0x19, 55, False)
        learn(self.amounts, s.ids[0], 0x1A, 150, False)
        self.assertEqual(self.plan().spell, 0x19)  # 55/3 > 100/8
        learn(self.amounts, s.ids[0], 0x19, 20, False)
        self.assertEqual(self.plan().spell, 0x1A)  # 20/3 < 100/8

    def test_stronger_healer_preferred_for_same_mp(self):
        s = self.s
        s.learn(0, [0x19]); s.learn(2, [0x19]); s.set_mp(2, 30)
        s.set_hp(1, 2)
        s.spells.learn(self.amounts, s.ids[0], 0x19, 50, False)
        s.spells.learn(self.amounts, s.ids[2], 0x19, 90, False)
        self.assertEqual(self.plan().caster, 2)

    def test_learning_exact_and_capped(self):
        learn, est = self.s.spells.learn, self.s.spells.heal_estimate
        self.assertEqual(est(self.amounts, 7, 0x19), (40, None))
        learn(self.amounts, 7, 0x19, 30, True)
        self.assertEqual(est(self.amounts, 7, 0x19), (30, False))
        learn(self.amounts, 7, 0x19, 20, True)   # kleinere Untergrenze aendert nichts
        self.assertEqual(est(self.amounts, 7, 0x19), (30, False))
        learn(self.amounts, 7, 0x19, 55, False)
        self.assertEqual(est(self.amounts, 7, 0x19), (55, True))

    def test_controller_logs_measurement(self):
        s = self.s
        s.set_hp(1, 30)
        ctl = s.spells.new(s.ctx, self.top)
        self.assertEqual(ctl.run()[0], 'healed')
        first = next(d for k, d in s.events if k == 'heal_use')
        self.assertIn('capped=0', first)
        self.assertIn('expected=40', first)
        self.assertEqual(s.spells.heal_estimate(self.amounts, s.ids[0], 0x19), (30, True))


@unittest.skipUnless(LuaRuntime, 'lupa required')
class GroupHealTests(unittest.TestCase):
    """15.11.: Zauber auf alle im Feld (R im Zielraster, Marken 0x11E4.. = 01) [DE-Menue]."""

    def setUp(self):
        self.s = SpellMenu()
        for i, mx in enumerate(MAX_HP):
            self.s.set_hp(i, mx-20)
        self.amounts = self.s.lua.table_from({})
        self.top = self.s.lua.table_from({'top_off': True, 'amounts': self.amounts})
        self.s.spells.learn(self.amounts, self.s.ids[0], 0x19, 30, False)  # Einzel: 30 gemessen

    def test_group_chosen_when_it_heals_more_per_mp_and_is_learned(self):
        s = self.s
        p = s.spells.plan(s.obs(), self.top)
        self.assertTrue(p.group)  # 4 x 15 / 3 MP > 20 / 3 MP
        ctl = s.spells.new(s.ctx, self.top)
        self.assertEqual(ctl.run()[0], 'healed')
        first = next(d for k, d in s.events if k == 'heal_use')
        self.assertIn('group=1', first)
        self.assertIn(('target', 'R'), s.inputs)
        self.assertEqual(s.spells.group_estimate(self.amounts, s.ids[0], 0x19, 0.5, 4), (15, True))
        self.assertEqual([s.hp(i) for i in range(4)], MAX_HP)

    def test_single_target_wins_when_only_one_is_wounded(self):
        s = self.s
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(1, 50)
        self.assertFalse(s.spells.plan(s.obs(), self.top).group)

    def test_no_group_with_fallen_member_but_group_allowed_when_critical(self):
        s = self.s
        s.learn(0, [0x19])  # keine Wiederbelebung bekannt
        s.fallen(3)
        p = s.spells.plan(s.obs(), self.top)
        self.assertFalse(p.group)
        s2 = SpellMenu()
        for i, mx in enumerate(MAX_HP):
            s2.set_hp(i, mx-20)
        s2.set_hp(2, 5)  # kritisch
        # 17.11.: Kritisch sperrt Mehrfachziele nicht mehr (Lauf 221728: 3-4x Valor einzeln).
        p2 = s2.spells.plan(s2.obs(), s2.lua.table_from({'top_off': True}))
        self.assertTrue(p2.group or p2.subset)

    def test_single_cast_after_group_reopens_menu_when_marks_stay(self):
        # 19.11. Episode 142558/2, Etage 28: Gruppe, danach Einzelziel -> Marken standen noch.
        s = self.s
        s.group_marks_stay = True
        s.set_hp(1, 40)   # nach der Gruppe (+15) noch deutlich verwundet
        ctl = s.spells.new(s.ctx, self.top)
        outcome, detail = ctl.run()
        self.assertEqual(outcome, 'healed', detail)
        uses = [d for k, d in s.events if k == 'heal_use']
        self.assertIn('group=1', uses[0])
        self.assertGreaterEqual(len(uses), 2)
        self.assertNotIn('spell_fault', [k for k, _ in s.events])
        first_r = s.inputs.index(('target', 'R'))
        self.assertIn(('target', 'B'), s.inputs[first_r:])

    def test_group_marks_must_appear_before_confirming(self):
        s = self.s
        s.group_r_works = False
        ctl = s.spells.new(s.ctx, self.top)
        outcome, detail = ctl.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('spell_group_not_marked', detail)
        self.assertNotIn(('target', 'A'), s.inputs)

    def test_capped_measurement_never_lowers_estimate(self):
        learn, est = self.s.spells.learn, self.s.spells.heal_estimate
        learn(self.amounts, 9, 0x19, 15, True, 40)  # Ziel war fast voll
        self.assertEqual(est(self.amounts, 9, 0x19), (40, False))


@unittest.skipUnless(LuaRuntime, 'lupa required')
class ValorSubsetPoisonTests(unittest.TestCase):
    """17.11.: Valor auf alle, Teilauswahl per A, Gift sperrt Gruppenheilung nicht."""

    def setUp(self):
        self.s = SpellMenu()

    def test_urgent_valor_goes_to_everyone_instead_of_one_by_one(self):
        s = self.s
        s.learn(0, [0x1E])
        s.set_mp(0, 60)
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx//3)
        p = s.spells.plan(s.obs())
        self.assertEqual((p.spell, bool(p.group)), (0x1E, True))

    def test_two_wounded_prefer_subset_of_two(self):
        s = self.s
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(0, MAX_HP[0]-40)
        s.set_hp(2, MAX_HP[2]-40)
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True, 'subset': True}))
        self.assertFalse(p.group)
        self.assertEqual([t.index for t in p.subset.values()], [0, 2])

    def test_two_wounded_get_single_heals_not_all(self):
        # 22.11. Nutzer: nur die Verletzten heilen - Teilgruppe, ohne Teilauswahl einzeln, nie auf alle.
        s = self.s
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(0, MAX_HP[0]-40)
        s.set_hp(2, MAX_HP[2]-40)
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True}))
        self.assertFalse(p.group)
        self.assertEqual([t.index for t in p.subset.values()], [0, 2])
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True, 'subset': False}))
        self.assertFalse(p.group)
        self.assertIsNone(p.subset)
        self.assertIn(p.target, (0, 2))
        for i in (1, 3):
            s.set_hp(i, MAX_HP[i]-40)        # vier Verletzte -> auf alle
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True}))
        self.assertTrue(p.group)

    def test_subset_protocol_marks_then_casts_only_on_chosen(self):
        s = self.s
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(0, MAX_HP[0]-40)
        s.set_hp(2, MAX_HP[2]-40)
        s.subset_mode = True
        ctl = s.spells.new(s.ctx, s.lua.table_from({'top_off': True, 'subset': True}))
        self.assertEqual(ctl.run()[0], 'healed')
        uses = [d for k, d in s.events if k == 'heal_use']
        self.assertIn('id=subset;n=2', uses[0])
        self.assertEqual(s.hp(1), MAX_HP[1])
        self.assertEqual(s.hp(3), MAX_HP[3])

    def test_first_A_casting_disables_subset_without_fault(self):
        s = self.s
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx)
        s.set_hp(0, MAX_HP[0]-40)
        s.set_hp(2, MAX_HP[2]-40)
        ctl = s.spells.new(s.ctx, s.lua.table_from({'top_off': True, 'subset': True}))
        self.assertEqual(ctl.run()[0], 'healed')
        self.assertTrue(any(k == 'spell_subset_unsupported' for k, _ in s.events))
        self.assertFalse(ctl.settings.subset)

    def test_poison_does_not_block_group_heal(self):
        s = self.s
        for i, mx in enumerate(MAX_HP):
            s.set_hp(i, mx-20)
        s.set_status(1, 1)
        p = s.spells.plan(s.obs(), s.lua.table_from({'top_off': True}))
        self.assertTrue(p.group or p.subset)

    def test_antidote_plan_targets_only_poisoned_and_needs_stock(self):
        s = self.s
        s.set_status(2, 1)
        cfg = s.lua.table_from({'item_id': 0x0A})
        p = s.module.plan(s.obs(), cfg)
        self.assertEqual((p.needed, p.reason), (False, 'no_recovery_item'))
        put16(s.b, 0xA8D, (1 << 9) | 0x0A)  # 1x Gegengift im Inventar
        p = s.module.plan(s.obs(), cfg)
        self.assertEqual((p.needed, p.reason, p.targets[1].index), (True, 'poisoned_member', 2))
        s.set_status(2, 0)
        self.assertFalse(s.module.plan(s.obs(), cfg).needed)


@unittest.skipUnless(LuaRuntime, 'lupa required')
class SerumTests(unittest.TestCase):
    """18.11.: Serum = 0x1C (US-ID, Annahme bis Gegenbeleg), 2 MP (Nutzer)."""

    def setUp(self):
        self.s = SpellMenu()
        self.s.learn(0, [0x19, 0x1C])
        self.s.set_status(2, 1)

    def test_serum_cures_poison_before_healing(self):
        s = self.s
        p = s.spells.plan(s.obs())
        self.assertEqual((p.spell, p.target, bool(p.cure)), (0x1C, 2, True))
        ctl = s.spells.new(s.ctx, s.lua.table_from({'group': False}))
        self.assertEqual(ctl.run()[0], 'healed')
        self.assertEqual(s.b[0xBAD+s.ids[2]*0xBE+0xF], 0)
        self.assertTrue(any(k == 'cure_use' and 'cured=1' in d for k, d in s.events))

    def test_failed_serum_retried_at_most_three_times(self):
        s = self.s
        s.serum_works = False
        ctl = s.spells.new(s.ctx, s.lua.table_from({'group': False}))
        self.assertEqual(ctl.run()[0], 'healed')
        self.assertEqual(sum(1 for k, _ in s.events if k == 'cure_use'), 3)
        self.assertEqual(s.b[0xBAD+s.ids[2]*0xBE+0xF], 1)  # bleibt fuer das Gegengift-Item

    def test_wrong_serum_cost_only_disables_serum(self):
        s = self.s
        s.bad_cost = True
        ctl = s.spells.new(s.ctx, s.lua.table_from({'group': False}))
        self.assertEqual(tuple(ctl.run()), ('skipped', 'serum_disabled'))
        self.assertFalse(ctl.disabled)
        self.assertFalse(ctl.settings.cure)
        self.assertEqual(s.screen, 'field')
