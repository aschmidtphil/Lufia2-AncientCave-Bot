"""Policy and menu protocol tests. Simulation is not German emulator approval."""
from contextlib import chdir
import csv
from pathlib import Path
import tempfile
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class HealingTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.core = load((LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.module = load((LUA/'lufia_healing.lua').read_text(encoding='utf-8'))
        self.b = synthetic()
        self.ids = [0, 5, 1, 3]
        self.b[0xA7A] = 4
        for i, (ident, hp, max_hp) in enumerate(zip(self.ids, [33, 38, 28, 32], [62, 102, 45, 81])):
            p = 0xBAD+ident*0xBE
            self.b[0xA7B+i] = ident
            put16(self.b, 0xA80+2*i, p)
            put16(self.b, p+0x11, hp)
            put16(self.b, p+0x25, max_hp)
            self.b[p+0x0E] = 5
            self.b[p+0x96:p+0xBA] = b'\xff'*36
        put16(self.b, 0xA8D, (10 << 9) | 2)
        self.frames = 0
        self.epoch = 0
        self.events = []
        self.inputs = []
        self.held = None
        self.screen = 'field'
        self.root_xy = [0, 0]
        self.command = 0
        self.item_row = 0
        self.item_top = 0
        self.top_bias = 0
        self.overflow = 90
        self.mark_presses = 0
        self.target_xy = [0, 0]
        self.marked = 255
        self.record = 0
        self.resource_id = 2
        self.menu_opens = True
        self.direct_bag = False
        self.ignore_directions = False
        self.effect = 'normal'
        self.heal_amount = 30
        self.delay_effect = 0
        self.delay_open = 0
        self.pending = None
        self.on_frame = lambda: None
        self.render_ram()
        ctx = self.lua.table_from({
            'read8': lambda a: self.b[a],
            'observe': lambda: self.core.decode(lambda a: self.b[a]),
            'frame': self.frame,
            'epoch': lambda: self.epoch,
            'emit': lambda k, v: self.events.append((k, v)),
        })
        self.controller = self.module.new(ctx)
        self.ctx = ctx

    def hp(self, index):
        p = 0xBAD+self.ids[index]*0xBE
        return int.from_bytes(self.b[p+0x11:p+0x13], 'little')

    def set_hp(self, index, hp):
        put16(self.b, 0xBAD+self.ids[index]*0xBE+0x11, hp)

    def stock(self):
        return self.core.decode(lambda a: self.b[a]).inventory[self.resource_id] or 0

    def use_resource(self, item_id, qty=3):
        self.resource_id = item_id
        put16(self.b, 0xA8D, (qty << 9) | item_id)
        self.controller = self.module.new(self.ctx, self.lua.table_from({'item_id': item_id}))

    def test_hi_and_ex_potion_use_their_own_inventory_id(self):
        for item in (3, 4):
            with self.subTest(item=item):
                self.setUp()
                self.use_resource(item, 10)
                self.assertEqual(self.controller.run(), ('healed', 5))
                self.assertEqual(self.stock(), 5)
                self.assertTrue(all('item='+str(item) in d for k, d in self.events if k == 'heal_use'))

    def test_regain_revives_fallen_member_and_verifies_status(self):
        self.use_resource(8, 2)
        self.set_hp(0, 0)
        self.b[0xBAD+0x0F] = 4
        others = [self.hp(i) for i in range(1, 4)]
        self.assertEqual(self.controller.run(), ('revived', 1))
        self.assertGreater(self.hp(0), 0)
        self.assertEqual(self.b[0xBAD+0x0F] & 4, 0)
        self.assertEqual(self.stock(), 1)
        self.assertEqual([self.hp(i) for i in range(1, 4)], others)
        self.assertEqual(sum(k == 'revive_use' for k, _ in self.events), 1)
        self.assertEqual(self.screen, 'field')

    def set_caster(self, index, mp, max_mp, spells=(0x19,)):
        p = 0xBAD+self.ids[index]*0xBE
        put16(self.b, p+0x13, mp)
        put16(self.b, p+0x27, max_mp)
        self.b[p+0x96:p+0xBA] = bytes(spells)+b'\xff'*(36-len(spells))

    def mp_controller(self, item_id, trigger='healing', stock=None, extra=None):
        self.resource_id = item_id
        slot = 0
        for ident, qty in (stock or {item_id: 2}).items():
            put16(self.b, 0xA8D+2*slot, (qty << 9) | ident)
            slot += 1
        options = {'item_id': item_id, 'max_uses': 1,
                   'mp_trigger': (lambda o: trigger) if not callable(trigger) else trigger}
        options.update(extra or {})
        self.controller = self.module.new(self.ctx, self.lua.table_from(options))

    def mp(self, index):
        p = 0xBAD+self.ids[index]*0xBE
        return int.from_bytes(self.b[p+0x13:p+0x15], 'little')

    def test_hi_magic_refills_caster_who_cannot_pay_strong(self):
        self.set_caster(3, 1, 60)  # Artea-like caster, Strong costs 3
        self.mp_controller(6)
        hp_before = [self.hp(i) for i in range(4)]
        self.assertEqual(self.controller.run(), ('restored', 1))
        self.assertEqual(self.mp(3), 46)
        self.assertEqual([self.hp(i) for i in range(4)], hp_before)
        self.assertEqual(self.stock(), 1)
        self.assertEqual(self.target_xy, [1, 1])
        self.assertTrue(any(k == 'mp_use' and 'mp=1>46' in d for k, d in self.events))
        self.assertEqual(self.screen, 'field')

    def test_mp_item_waits_for_the_spell_controller_trigger(self):
        self.set_caster(3, 1, 60)
        self.mp_controller(6, trigger=None, extra={'mp_proactive': False})
        self.assertEqual(self.controller.run(), ('skipped', 'spells_affordable'))
        self.assertEqual(self.inputs, [])

    def test_proactive_refill_without_waste(self):
        # 19.11. Nutzer: MP-Items freizuegig, aber nicht 45 MP auf 10 fehlende.
        self.set_caster(3, 1, 60)                       # 1/60, kein Heilbedarf
        self.mp_controller(6, trigger=None)
        self.assertEqual(self.controller.run(), ('restored', 1))
        self.assertEqual(self.mp(3), 46)
        self.set_caster(3, 30, 60)                      # 50 %, Defizit 30 < 45
        self.mp_controller(6, trigger=None)
        self.assertEqual(self.controller.run(), ('skipped', 'no_mp_refill_needed'))
        self.mp_controller(5, trigger=None, stock={5: 2, 6: 1})   # Magic jar (8) passt
        self.assertEqual(self.controller.run(), ('restored', 1))
        self.set_caster(3, 50, 60)                      # 83 %: nicht nachfuellen
        self.mp_controller(5, trigger=None)
        self.assertEqual(self.controller.run(), ('skipped', 'no_mp_refill_needed'))

    def test_proactive_refill_prefers_largest_fitting_item(self):
        self.set_caster(3, 0, 100)                      # Defizit 100: Ex-Magic (97) passt
        self.mp_controller(6, trigger=None, stock={6: 1, 7: 1})
        self.assertEqual(self.controller.run(), ('skipped', 'other_mp_item_preferred'))
        choose = self.module.choose_mp_refill
        self.assertEqual(choose(self.lua.table_from({5: 1, 6: 1, 7: 1}), 50), 6)
        self.assertEqual(choose(self.lua.table_from({6: 1}), 40), None)

    def test_rally_only_caster_is_a_healer_for_refill(self):
        self.set_caster(3, 2, 60, spells=(0x1D,))
        self.mp_controller(6, trigger=None)
        self.assertEqual(self.controller.run(), ('restored', 1))

    def test_member_without_healing_spell_gets_no_mp_item(self):
        self.set_caster(3, 1, 60, spells=(0x00,))
        self.mp_controller(6)
        self.assertEqual(self.controller.run(), ('skipped', 'no_mp_target'))
        self.assertEqual(self.stock(), 2)

    def test_smallest_sufficient_mp_item_is_preferred(self):
        self.set_caster(3, 0, 40)
        self.mp_controller(7, stock={6: 1, 7: 1})
        self.assertEqual(self.controller.run(), ('skipped', 'other_mp_item_preferred'))
        self.mp_controller(6, stock={6: 1, 7: 1})
        self.assertEqual(self.controller.run(), ('restored', 1))
        self.assertEqual(self.mp(3), 40)
        inv = self.core.decode(lambda a: self.b[a]).inventory
        self.assertEqual((inv[6], inv[7]), (None, 1))

    def test_choose_mp_item_falls_back_to_largest_stock(self):
        choose = self.module.choose_mp_item
        self.assertEqual(choose(self.lua.table_from({5: 3, 6: 1}), 90), 6)
        self.assertEqual(choose(self.lua.table_from({5: 3, 7: 1}), 5), 5)
        self.assertEqual(choose(self.lua.table_from({}), 5), None)

    def test_mp_item_without_observed_mp_gain_stops(self):
        self.set_caster(3, 1, 60)
        self.mp_controller(6)
        self.effect = 'none'
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('heal_effect_not_observed', reason)
        self.assertTrue(any(k == 'mp_fault' for k, _ in self.events))

    def test_miracle_revives_and_is_deferred_while_regain_exists(self):
        self.set_hp(0, 0)
        self.b[0xBAD+0x0F] = 4
        self.mp_controller(9, stock={8: 1, 9: 2}, extra={'defer_to': self.lua.table_from([8])})
        self.assertEqual(self.controller.run(), ('skipped', 'deferred_to_8'))
        self.mp_controller(9, stock={9: 2, 8: 0}, extra={'defer_to': self.lua.table_from([8]), 'max_uses': 4})
        put16(self.b, 0xA8F, 0)
        self.set_caster(0, 0, 30)
        self.assertEqual(self.controller.run(), ('revived', 1))
        self.assertEqual(self.hp(0), 62)
        self.assertEqual(self.mp(0), 30)
        self.assertEqual(self.b[0xBAD+0x0F] & 4, 0)
        self.assertEqual(self.stock(), 1)

    def test_miracle_heals_critical_living_member_when_nothing_else_heals(self):
        # 24.11. Nutzer: Heilsirup auch zum Heilen (Lauf 210046: Maxim 7/108 KP ueber drei Etagen).
        self.set_hp(0, 5)
        opts = {'defer_to': self.lua.table_from([8]), 'max_uses': 4, 'heal_critical_below': 0.25}
        self.mp_controller(9, stock={8: 1}, extra=opts)                 # kein Heilsirup im Beutel
        self.assertEqual(self.controller.run(), ('skipped', 'no_recovery_item'))
        self.mp_controller(9, stock={9: 1, 8: 1, 2: 1}, extra=opts)     # Kraftwasser da -> erst das
        self.assertEqual(self.controller.run()[0], 'skipped')
        put16(self.b, 0xA8D+4, 0)                                       # Kraftwasser wieder weg
        self.mp_controller(9, stock={9: 1, 8: 1}, extra=opts)
        regain_before = self.core.decode(lambda a: self.b[a]).inventory[8]
        self.assertEqual(self.controller.run(), ('revived', 1), self.events)
        self.assertGreater(self.hp(0), 5)
        o = self.core.decode(lambda a: self.b[a])
        self.assertEqual(o.inventory[8], regain_before)                  # Heiltrank bleibt
        self.assertFalse(o.inventory[9])
        self.assertTrue(any(k == 'revive_start' and 'miracle_heal_critical' in d for k, d in self.events))
        # ohne Option wie bisher: nur Beleben
        self.set_hp(0, 5)
        self.mp_controller(9, stock={9: 1}, extra={'max_uses': 4})
        self.assertEqual(self.controller.run()[0], 'skipped')

    def test_miracle_refills_mp_of_empty_healer(self):
        # 05.12. Nutzer (Serie 5 Lauf 9): Maxim/Artea ohne MP, 11 Heilsirup im Beutel -> Heilsirup fuer MP.
        self.set_caster(0, 2, 100)
        opts = {'max_uses': 4, 'miracle_mp_below': 0.20, 'miracle_mp_min_stock': 4}
        self.mp_controller(9, stock={9: 3}, extra=opts)                  # Reserve zum Beleben bleibt
        self.assertEqual(self.controller.run()[0], 'skipped')
        self.mp_controller(9, stock={9: 5, 6: 1}, extra=opts)            # anderes MP-Item zuerst
        self.assertEqual(self.controller.run()[0], 'skipped')
        put16(self.b, 0xA8D+2, 0)
        # 06.12. Serie ab 58: Ziel mit vollen KP -> nur MP steigen; das muss als Wirkung zaehlen.
        for i in range(4):
            self.set_hp(i, int.from_bytes(self.b[0xBAD+self.ids[i]*0xBE+0x25:0xBAD+self.ids[i]*0xBE+0x27], 'little'))
        self.mp_controller(9, stock={9: 5}, extra=opts)
        result = self.controller.run()
        self.assertTrue(any(k == 'revive_start' and 'miracle_mp_refill' in d for k, d in self.events), self.events)
        self.assertFalse(any(k.endswith('_fault') for k, d in self.events), self.events)
        self.assertNotEqual(result[0], 'fault', result)
        self.assertEqual(self.mp(0), 100, result)
        self.assertEqual(self.stock(), 4)

    def stat_controller(self, item_id, qty=2):
        self.resource_id = item_id
        put16(self.b, 0xA8D, (qty << 9) | item_id)
        self.controller = self.module.new(self.ctx, self.lua.table_from({'item_id': item_id, 'max_uses': 20}))

    def test_power_potions_all_go_to_dekar(self):
        self.stat_controller(0x13, 2)
        p = 0xBAD+5*0xBE
        self.assertEqual(self.controller.run(), ('boosted', 2))
        self.assertEqual(self.b[p+0x40+0x13], 6)
        self.assertEqual(self.target_xy, [1, 0])  # Dekar is party index 1
        self.assertEqual(self.stock(), 0)
        self.assertTrue(all('bytes=53:' in d for k, d in self.events if k == 'stat_use'))
        self.assertEqual(self.screen, 'field')

    def test_mind_potion_goes_to_artea_and_life_potion_may_raise_max_hp(self):
        self.stat_controller(0x15, 1)
        self.assertEqual(self.controller.run(), ('boosted', 1))
        self.assertEqual(self.target_xy, [1, 1])  # Artea is party index 3
        self.setUp()
        self.stat_controller(0x11, 1)
        self.assertEqual(self.controller.run(), ('boosted', 1))
        self.assertEqual(int.from_bytes(self.b[0xBAD+5*0xBE+0x25:0xBAD+5*0xBE+0x27], 'little'), 107)

    def test_fallen_dekar_falls_back_to_maxim(self):
        self.set_hp(1, 0)
        self.b[0xBAD+5*0xBE+0x0F] = 4
        self.stat_controller(0x16, 1)
        self.assertEqual(self.controller.run(), ('boosted', 1))
        self.assertEqual(self.target_xy, [0, 0])

    def test_stat_item_without_record_change_is_a_fault(self):
        self.stat_controller(0x14, 1)
        self.effect = 'no_stat'
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('no_stat_change_observed', reason)

    def equip(self, index, slot, item):
        put16(self.b, 0xBAD+self.ids[index]*0xBE+0x66+2*slot, item)

    def equipment(self, index):
        p = 0xBAD+self.ids[index]*0xBE+0x66
        return [int.from_bytes(self.b[p+2*j:p+2*j+2], 'little') % 512 for j in range(6)]

    def test_curselifter_lifts_curse_on_each_cursed_member(self):
        self.equip(1, 0, 76)       # Dekar: Amokklinge (verflucht)
        self.equip(0, 2, 267)      # Maxim: Reflektor (verflucht)
        self.equip(2, 0, 77)       # Guy: Amokklinge (normal) bleibt unberuehrt
        self.stat_controller(0x2C, 3)
        self.assertEqual(self.controller.run(), ('uncursed', 2))
        self.assertEqual(self.equipment(1)[0], 77)
        self.assertEqual(self.equipment(0)[2], 268)
        self.assertEqual(self.equipment(2)[0], 77)
        self.assertEqual(self.stock(), 1)
        uses = [d for k, d in self.events if k == 'curse_use']
        self.assertEqual(len(uses), 2, self.events)
        self.assertIn('76', uses[-1]+uses[0])
        self.assertEqual(self.screen, 'field')

    def test_curselifter_spares_member_with_deadly_weapon(self):
        # 29.11.: Todesschwert (0x045) wirkt nur verflucht - Maxim bekommt keinen Fluchheiler,
        # auch wenn er noch ein anderes verfluchtes Teil traegt; Dekar wird weiter entflucht.
        self.equip(0, 0, 0x045)
        self.equip(0, 2, 267)
        self.equip(1, 0, 76)
        self.stat_controller(0x2C, 3)
        self.assertEqual(self.controller.run(), ('uncursed', 1))
        self.assertEqual(self.equipment(0)[0], 0x045)
        self.assertEqual(self.equipment(0)[2], 267)
        self.assertEqual(self.equipment(1)[0], 77)

    def test_last_curselifter_is_reserved_for_floor_99(self):
        # 01.12. [Nutzer]: Fluchheiler fuer Etage 99 aufbewahren (je Todeswaffen-Traeger einer).
        self.equip(0, 0, 0x045)
        self.equip(1, 0, 76)
        self.stat_controller(0x2C, 1)
        self.controller.run()
        self.assertEqual(self.equipment(1)[0], 76)
        self.assertEqual(self.stock(), 1)

    def test_deadly_weapons_are_released_in_boss_room(self):
        # 07.12. [Nutzer: 99 = Bossetage]: im Bossraum (Karte F1, RAM 99) bekommen die Todeswaffen-Traeger den
        # Fluchheiler.
        self.b[0x1E696] = 99
        self.b[0x05AC], self.b[0x05AD] = 0xF1, 0x00
        self.equip(0, 0, 0x045)
        self.equip(1, 0, 76)
        self.stat_controller(0x2C, 2)
        self.assertEqual(self.controller.run(), ('uncursed', 2))
        self.assertEqual(self.equipment(0)[0], 0x046)
        self.assertEqual(self.equipment(1)[0], 77)

    def test_deadly_weapon_kept_on_floor_98(self):
        # 07.12. [DE Lauf 091723]: die normale Etage 98 hat schon RAM 99 - dort noch nicht entfluchen.
        for raw in (98, 99):
            self.b[0x1E696] = raw
            self.b[0x05AC], self.b[0x05AD] = 0xF0, 0x00
            self.equip(0, 0, 0x045)
            self.stat_controller(0x2C, 2)
            self.assertEqual(self.controller.run(), ('skipped', 'no_cursed_item'))
            self.assertEqual(self.equipment(0)[0], 0x045)

    def test_curselifter_is_kept_without_cursed_equipment(self):
        self.equip(1, 0, 77)
        self.stat_controller(0x2C, 1)
        self.assertEqual(self.controller.run(), ('skipped', 'no_cursed_item'))
        self.assertEqual(self.inputs, [])

    def test_curselifter_without_observed_change_is_a_fault(self):
        self.equip(1, 1, 210)
        self.stat_controller(0x2C, 2)
        self.effect = 'no_stat'
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('curse_not_lifted', reason)
        self.assertEqual(self.screen, 'field')

    def test_regain_is_not_spent_on_living_members(self):
        self.use_resource(8, 2)
        self.assertEqual(self.controller.run(), ('skipped', 'healthy'))
        self.assertEqual(self.stock(), 2)
        self.assertEqual(self.inputs, [])

    def test_regain_without_observed_effect_stops_after_one_application(self):
        self.use_resource(8, 2)
        self.set_hp(0, 0)
        self.b[0xBAD+0x0F] = 4
        self.effect = 'none'
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('heal_effect_not_observed', reason)
        self.assertEqual(sum(s == 'target' and k == 'A' for s, k in self.inputs), 1)
        self.assertEqual(self.stock(), 2)

    def render_ram(self):
        self.b[0x6A] = 0x83 if self.screen == 'field' else 0x82
        self.b[0x562] = 0 if self.screen == 'field' else 0x30
        for slot, (columns, rows) in enumerate([(2, 4), (0, 0), (3, 1), (0, 0), (1, 6), (2, 2)]):
            self.b[0x14F1+slot], self.b[0x14F7+slot] = columns, rows
        # Scroll model: top only moves when the cursor leaves the 6 visible rows.
        self.item_top = min(self.item_top, self.item_row)
        self.item_top = max(self.item_top, self.item_row-5)
        for slot, (column, row) in [(0, self.root_xy), (2, [self.command, 0]),
                                   (4, [0, self.item_row-self.item_top]), (5, self.target_xy)]:
            self.b[0x14D9+slot], self.b[0x14EB+slot] = column, row
        put16(self.b, 0x14B5, self.item_top+self.top_bias)
        put16(self.b, 0x14B7, self.overflow if self.screen in ('items', 'target') else 0)
        put16(self.b, 0x14A9, {'field': 0, 'root': 5, 'commands': 7, 'items': 9, 'target': 10}[self.screen])
        put16(self.b, 0x14B3, self.target_xy[0]+2*self.target_xy[1] if self.screen == 'target' else 0)
        put16(self.b, 0x14AF, self.marked)
        self.b[0x14BF] = 2 if self.screen == 'target' else 0
        self.b[0x9D1] = 0
        put16(self.b, 0xA06, self.record)

    def apply(self):
        if self.effect == 'none':
            return
        index = self.target_xy[0]+2*self.target_xy[1]
        if self.effect == 'wrong_character':
            index = (index+1) % 4
        p = 0xBAD+self.ids[index]*0xBE
        max_hp = int.from_bytes(self.b[p+0x25:p+0x27], 'little')
        # 24.11. Nutzer: Heilsirup (9) heilt auch Lebende voll (KP+MP); Heiltrank (8) nur zum Beleben.
        if self.resource_id == 8 or self.resource_id == 9 and self.hp(index) == 0:
            if self.hp(index) != 0:
                raise AssertionError('revival item applied to a living character')
            self.b[p+0x0F] &= ~4
        if self.resource_id == 0x2C:
            # 26.11. Hypothese (DE-ROM-Paare): Fluchheiler macht aus verflucht N das normale N+1.
            if self.effect != 'no_stat':
                for j in range(6):
                    off = p+0x66+2*j
                    raw = int.from_bytes(self.b[off:off+2], 'little')
                    if raw % 512 in (76, 210, 267, 0x045, 0x07D, 0x092):
                        put16(self.b, off, raw+1)
            off = 0xA8D+self.marked
            raw = int.from_bytes(self.b[off:off+2], 'little')
            qty = raw//512-1
            put16(self.b, off, (qty << 9) | self.resource_id if qty > 0 else 0)
            if qty == 0:
                self.screen = 'items'
            return
        if 0x11 <= self.resource_id <= 0x16:
            if self.effect == 'no_stat':
                pass
            else:
                self.b[p+0x40+self.resource_id] += 3  # synthetic stat byte
                if self.resource_id == 0x11:
                    put16(self.b, p+0x25, max_hp+5)
            off = 0xA8D+self.marked
            raw = int.from_bytes(self.b[off:off+2], 'little')
            qty = raw//512-1
            put16(self.b, off, (qty << 9) | self.resource_id if qty > 0 else 0)
            if qty == 0:
                self.screen = 'items'
            return
        if self.resource_id in (5, 6, 7, 9):
            max_mp = int.from_bytes(self.b[p+0x27:p+0x29], 'little')
            mp = int.from_bytes(self.b[p+0x13:p+0x15], 'little')
            put16(self.b, p+0x13, min(max_mp, mp+{5: 8, 6: 45, 7: 97, 9: 999}[self.resource_id]))
        if self.resource_id not in (5, 6, 7):
            self.set_hp(index, min(max_hp, self.hp(index)+(999 if self.resource_id == 9 else self.heal_amount)))
        off = 0xA8D+self.marked
        raw = int.from_bytes(self.b[off:off+2], 'little')
        qty = raw//512-(2 if self.effect == 'double_consumption' else 1)
        put16(self.b, off, (qty << 9) | self.resource_id if qty > 0 else 0)
        if qty == 0:
            self.screen = 'items'

    def action(self, key):
        self.inputs.append((self.screen, key))
        if key == 'X' and self.screen == 'field' and self.menu_opens:
            if self.delay_open:
                self.pending = (self.frames+self.delay_open, lambda: setattr(self, 'screen', 'root'))
            else:
                self.screen = 'root'
        elif key == 'B':
            if self.screen == 'target':
                self.screen = 'items'
            elif self.screen == 'items':
                if self.marked != 255:
                    self.marked = 255
                else:
                    self.screen = 'commands'
            elif self.screen == 'commands':
                self.screen = 'root'
            elif self.screen == 'root':
                self.screen = 'field'
        elif key == 'A':
            if self.screen == 'root':
                if self.root_xy != [0, 0]:
                    raise AssertionError('confirmed wrong root menu command')
                self.screen = 'items' if self.direct_bag else 'commands'
                self.marked = 255
            elif self.screen == 'commands':
                if self.command != 0:
                    raise AssertionError('confirmed SORT or WEG')
                self.screen = 'items'
                self.marked = 255
            elif self.screen == 'items':
                if self.marked == 255:
                    self.mark_presses += 1
                    self.marked = 2*self.item_row
                else:
                    raw = int.from_bytes(self.b[0xA8D+self.marked:0xA8F+self.marked], 'little')
                    if raw % 512 != self.resource_id:
                        raise AssertionError('applied foreign item')
                    self.record = self.resource_id
                    self.screen = 'target'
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
            elif self.screen == 'commands':
                self.command = min(2, max(0, self.command+dx))
            elif self.screen == 'items':
                self.item_row = min(95, max(0, self.item_row+dy))
            elif self.screen == 'target':
                self.target_xy = [min(1, max(0, self.target_xy[0]+dx)), min(1, max(0, self.target_xy[1]+dy))]

    def frame(self, buttons):
        self.frames += 1
        if self.frames > 12000:
            raise AssertionError('unbounded healing')
        key = next(iter(dict(buttons.items())), None)
        if key and key != self.held:
            self.action(key)
        self.held = key
        if self.pending and self.frames >= self.pending[0]:
            pending = self.pending[1]
            self.pending = None
            pending()
        self.render_ram()
        self.on_frame()

    def plan(self):
        return self.module.plan(self.core.decode(lambda a: self.b[a]))

    def test_low_party_starts_healing(self):
        p = self.plan()
        self.assertTrue(p.needed)
        self.assertAlmostEqual(p.fraction, 131/290)
        self.assertEqual(p.targets[1].id, 5)

    def test_healthy_total_does_not_hide_critical_member(self):
        for i, mx in enumerate([62, 102, 45, 81]):
            self.set_hp(i, mx)
        self.set_hp(0, 30)  # one moderately hurt member, healthy total
        self.assertFalse(self.plan().needed)
        self.set_hp(0, 5)
        self.assertTrue(self.plan().needed)
        self.assertEqual(self.plan().reason, 'critical_member')

    def test_sixty_percent_threshold_is_strict(self):
        for i, ident in enumerate(self.ids):
            put16(self.b, 0xBAD+ident*0xBE+0x25, 100)
            self.set_hp(i, 60)
        self.assertFalse(self.plan().needed)
        self.set_hp(0, 59)
        self.assertTrue(self.plan().needed)

    def test_dead_members_are_never_potion_targets(self):
        self.set_hp(0, 0)
        self.b[0xBAD+0xF] = 4
        self.assertTrue(self.plan().needed)
        self.assertNotIn(0, [t.id for t in self.plan().targets.values()])

    def test_no_revive_loop_if_living_members_are_healthy(self):
        self.set_hp(0, 0)
        for i, mx in [(1, 102), (2, 45), (3, 81)]:
            self.set_hp(i, mx)
        self.assertFalse(self.plan().needed)
        self.assertEqual(self.controller.run()[0], 'skipped')
        self.assertEqual(self.inputs, [])

    def test_no_stock_sends_no_menu_input(self):
        put16(self.b, 0xA8D, 0)
        self.assertEqual(self.controller.run(), ('skipped', 'no_kraftwasser'))
        self.assertEqual(self.inputs, [])

    def test_invalid_party_sends_no_menu_input(self):
        put16(self.b, 0xA80, 0xFFFF)
        self.assertEqual(self.controller.run(), ('skipped', 'invalid_party'))
        self.assertEqual(self.inputs, [])

    def test_reported_party_reaches_target_using_five_bottles(self):
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual([self.hp(i) for i in range(4)], [62, 98, 45, 62])
        self.assertEqual(self.stock(), 5)
        self.assertEqual(self.screen, 'field')
        self.assertEqual(sum(k == 'heal_use' for k, _ in self.events), 5)

    def test_de_bag_skips_command_cursor_without_missing_a_or_extra_a(self):
        self.direct_bag = True
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertFalse(any(s == 'commands' and k == 'A' for s, k in self.inputs))
        self.assertEqual(sum(s == 'target' and k == 'A' for s, k in self.inputs), 5)

    def test_recorded_de_failure_snapshot_with_direct_bag(self):
        path = ROOT/'Lufia_RAM_Lab/monitor_20261109_205715_000_mark_058_WRAM.bin'
        if not path.exists():
            self.skipTest('private failure capture unavailable')
        self.b = bytearray(path.read_bytes())
        self.assertEqual(self.module.menu(lambda a: self.b[a]).cursor, 9)
        # Menu work overwrites the field raster (0E at the player's cell).
        # Restore the corresponding pre-menu grid just as the game does on exit.
        grid = ROOT/'Lufia_RAM_Lab/run_20261109_205716_floor_01_field_grid.bin'
        self.b[0x4000:0x6000] = grid.read_bytes()
        self.direct_bag = True
        self.render_ram()  # Return to field; emulate the now-observed direct item entry.
        before = self.stock()
        outcome, used = self.controller.run()
        self.assertEqual(outcome, 'healed')
        self.assertGreater(used, 0)
        self.assertEqual(before-self.stock(), used)

    def test_moved_item_and_remembered_cursors_are_handled(self):
        put16(self.b, 0xA8D, (1 << 9) | 0x108)
        put16(self.b, 0xA8D+6, (10 << 9) | 2)
        self.root_xy = [1, 3]
        self.command = 2
        self.item_row = 5
        self.target_xy = [1, 1]
        self.render_ram()
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual(self.stock(), 5)
        self.assertEqual(int.from_bytes(self.b[0xA8D:0xA8F], 'little'), 0x308)

    def test_list_navigation_marks_only_the_target_slot(self):
        put16(self.b, 0xA8D, (1 << 9) | 0x108)
        put16(self.b, 0xA8D+2, (1 << 9) | 0x143)
        put16(self.b, 0xA8D+20, (10 << 9) | 2)  # slot 10, beyond the first page
        self.render_ram()
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual(self.mark_presses, 1)
        self.assertFalse(any(s == 'items' and k == 'B' for s, k in self.inputs[:12]))
        self.assertEqual(self.item_top, 5)  # scrolled list, slot = top + visible row

    def test_de_regain_layout_top3_row0_to_slot8(self):
        """Measured DE run 185603: row 0 marked slot 3, row 5 marked slot 8 (Regain)."""
        self.use_resource(8, 3)
        for slot in range(3, 8):
            put16(self.b, 0xA8D+2*slot, (1 << 9) | (0x40+slot))
        self.set_hp(0, 0)
        self.b[0xBAD+0x0F] = 4
        self.direct_bag = True
        self.item_top, self.item_row = 3, 3
        put16(self.b, 0xA8D+16, (3 << 9) | 8)
        put16(self.b, 0xA8D, 0)
        self.render_ram()
        self.assertEqual(self.controller.run(), ('revived', 1))
        self.assertEqual(self.mark_presses, 1)
        items = [k for s, k in self.inputs if s == 'items']
        self.assertEqual(items[:5], ['Down']*5)
        self.assertNotIn('B', items[:6])

    def test_upward_navigation_from_scrolled_list(self):
        put16(self.b, 0xA8D, 0)
        put16(self.b, 0xA8D+4, (10 << 9) | 2)  # slot 2
        self.item_top, self.item_row = 20, 24
        self.render_ram()
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual(self.mark_presses, 1)

    def test_wrong_top_row_hypothesis_stops_before_confirmation(self):
        put16(self.b, 0xA8D, (1 << 9) | 0x108)
        put16(self.b, 0xA8D+20, (10 << 9) | 2)
        self.top_bias = 1  # 14B5 would not be the true top in this scenario
        self.render_ram()
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('marked_slot_mismatch', reason)
        self.assertEqual(self.mark_presses, 1)
        self.assertNotIn('target', [s for s, _ in self.inputs])
        self.assertEqual(self.stock(), 10)
        self.assertEqual(self.screen, 'field')

    def test_unexpected_list_geometry_sends_no_item_a(self):
        put16(self.b, 0xA8D+20, (10 << 9) | 2)
        put16(self.b, 0xA8D, 0)
        self.overflow = 0
        self.render_ram()
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('list_position_unknown', reason)
        self.assertEqual(self.mark_presses, 0)
        self.assertEqual(self.stock(), 10)

    def test_heal_input_logs_list_top_and_overflow(self):
        self.controller.run()
        item_inputs = [d for k, d in self.events if k == 'heal_input' and 'cursor=09' in d]
        self.assertTrue(item_inputs)
        self.assertTrue(all(';top=' in d and ';overflow=90' in d for d in item_inputs))

    def test_changed_party_order_uses_current_slots(self):
        self.ids = [3, 1, 5, 0]
        for i, ident in enumerate(self.ids):
            self.b[0xA7B+i] = ident
            put16(self.b, 0xA80+2*i, 0xBAD+ident*0xBE)
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual([self.hp(i) for i in range(4)], [62, 45, 98, 62])

    def test_healing_amount_is_read_instead_of_assuming_exactly_thirty(self):
        self.heal_amount = 31
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual([self.hp(i) for i in range(4)], [62, 100, 45, 63])

    def test_last_bottle_returns_to_field(self):
        put16(self.b, 0xA8D, (1 << 9) | 2)
        self.assertEqual(self.controller.run(), ('healed', 1))
        self.assertEqual(self.stock(), 0)
        self.assertEqual(self.screen, 'field')

    def test_delayed_menu_and_effect_wait_without_repeated_confirmation(self):
        self.delay_open = 65
        self.delay_effect = 90
        self.assertEqual(self.controller.run(), ('healed', 5))
        self.assertEqual(sum(s == 'target' and k == 'A' for s, k in self.inputs), 5)

    def test_no_effect_stops_after_one_application_attempt(self):
        self.effect = 'none'
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('heal_effect_not_observed', reason)
        self.assertEqual(sum(s == 'target' and k == 'A' for s, k in self.inputs), 1)
        self.assertEqual(self.stock(), 10)
        self.assertEqual(self.screen, 'field')
        old = list(self.inputs)
        self.assertEqual(self.controller.run(), 'disabled')
        self.assertEqual(self.inputs, old)

    def test_double_consumption_is_not_accepted_as_success(self):
        self.effect = 'double_consumption'
        outcome, reason = self.controller.run()
        self.assertEqual(outcome, 'fault')
        self.assertIn('wrong_item_consumption', reason)
        self.assertFalse(any(k == 'heal_use' for k, _ in self.events))

    def test_wrong_character_healing_does_not_trigger_another_application(self):
        self.effect = 'wrong_character'
        self.assertEqual(self.controller.run()[0], 'fault')
        self.assertEqual(sum(s == 'target' and k == 'A' for s, k in self.inputs), 1)

    def test_menu_open_failure_sends_no_a_on_field(self):
        self.menu_opens = False
        self.assertEqual(self.controller.run()[0], 'fault')
        self.assertEqual(self.inputs, [('field', 'X')])

    def test_unresponsive_cursor_never_confirms_wrong_command(self):
        self.root_xy = [1, 3]
        self.ignore_directions = True
        self.assertEqual(self.controller.run()[0], 'fault')
        self.assertFalse(any(k == 'A' for _, k in self.inputs))

    def test_manual_takeover_sends_no_cleanup_keys(self):
        def takeover():
            self.epoch = 1
        self.on_frame = takeover
        self.assertEqual(self.controller.run(), ('fault', 'manual_takeover'))
        self.assertEqual(self.inputs, [('field', 'X')])

    def test_battle_interruption_sends_no_cleanup_keys(self):
        self.on_frame = lambda: self.b.__setitem__(0xA13, 255)
        self.assertEqual(self.controller.run(), ('fault', 'battle_interrupted'))
        self.assertEqual(self.inputs, [('field', 'X')])

    def test_context_change_sends_no_more_menu_keys(self):
        self.on_frame = lambda: self.b.__setitem__(0x1E696, 2)
        self.assertEqual(self.controller.run(), ('fault', 'field_context_changed'))
        self.assertEqual(self.inputs, [('field', 'X')])

    def test_real_german_heal_captures_support_target_cursor_and_inventory(self):
        files = sorted((ROOT/'Lufia_RAM_Lab').glob('*manual_WRAM_7E7F_full.bin'))
        if len(files) != 2:
            self.skipTest('private captures unavailable')
        obs = []
        for f in files:
            raw = f.read_bytes()
            m = self.module.menu(lambda a: raw[a])
            self.assertEqual((m.cursor, m.columns, m.rows, m.selection_mode, m.record_id), (10, 2, 2, 2, 2))
            obs.append(self.core.decode(lambda a: raw[a]))
        self.assertEqual(obs[0].inventory[2]-obs[1].inventory[2], 1)
        self.assertEqual(obs[1].party[1].hp-obs[0].party[1].hp, 29)  # clamped at max 62

    def test_without_heal_spell_potions_from_ninety_percent(self):
        # 24.11. Nutzer: ohne Heilzauber in der Gruppe Traenke schon unter 90 % (ab 3 Traenken).
        for k in range(96):
            put16(self.b, 0xA8D+2*k, 0)
        put16(self.b, 0xA8D, 2 | (5 << 9))           # 5x Kraftwasser
        for ident in self.ids:                        # alle auf 80 %
            p_ = 0xBAD+ident*0xBE
            mx = self.b[p_+0x25] | (self.b[p_+0x26] << 8)
            put16(self.b, p_+0x11, int(mx*0.8))
        opts = self.lua.table_from({'item_id': 2, 'no_spell_threshold': 0.9})
        o = self.core.decode(lambda a: self.b[a])
        self.assertFalse(self.module.plan(o, self.lua.table_from({'item_id': 2})).needed)   # alte Regel: 60 %
        p = self.module.plan(o, opts)
        self.assertTrue(p.needed)
        self.assertEqual(p.reason, 'no_heal_spell_below_90')
        put16(self.b, 0xA8D, 2 | (2 << 9))           # nur 2 Traenke -> sparen
        self.assertFalse(self.module.plan(self.core.decode(lambda a: self.b[a]), opts).needed)
        put16(self.b, 0xA8D, 2 | (5 << 9))
        self.b[0xBAD+self.ids[0]*0xBE+0x96] = 0x19   # Maxim kennt Strong -> wieder 60 %
        self.assertFalse(self.module.plan(self.core.decode(lambda a: self.b[a]), opts).needed)

    def test_kraftwasser_only_when_thirty_hp_missing(self):
        # 25.11. Nutzer: Kraftwasser (~30 KP) nicht fuer 5-10 fehlende KP verbrauchen.
        for k in range(96):
            put16(self.b, 0xA8D+2*k, 0)
        put16(self.b, 0xA8D, 2 | (5 << 9))
        opts = self.lua.table_from({'item_id': 2, 'no_spell_threshold': 0.9, 'min_missing': 30})
        p0 = 0xBAD+self.ids[0]*0xBE
        put16(self.b, p0+0x25, 200)                    # Maxim max 200
        for ident in self.ids[1:]:
            p_ = 0xBAD+ident*0xBE
            put16(self.b, p_+0x11, self.b[p_+0x25] | (self.b[p_+0x26] << 8))   # andere voll
        put16(self.b, p0+0x11, 175)                    # 25 fehlen, 87,5 %
        o = self.core.decode(lambda a: self.b[a])
        self.assertFalse(self.module.plan(o, opts).needed)
        self.assertTrue(self.module.plan(o, self.lua.table_from({'item_id': 2, 'no_spell_threshold': 0.9})).needed)
        put16(self.b, p0+0x11, 170)                    # 30 fehlen
        self.assertTrue(self.module.plan(self.core.decode(lambda a: self.b[a]), opts).needed)
        put16(self.b, p0+0x25, 40)                     # kleine Figur: 13/40 kritisch, 27 fehlen
        put16(self.b, p0+0x11, 13)
        self.assertTrue(self.module.plan(self.core.decode(lambda a: self.b[a]), opts).needed)

    def test_bot_heals_before_first_navigation_action(self):
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: self.b[a]})
        pad = {}
        def set_pad(buttons, port):
            nonlocal pad
            pad = dict(buttons.items())
        def advance():
            prior = self.screen
            self.frame(self.lua.table_from(pad))
            if prior == 'field' and self.screen == 'field':
                for key, dx, dy in [('Right', 1, 0), ('Left', -1, 0), ('Down', 0, 1), ('Up', 0, -1)]:
                    if pad.get(key):
                        x, y = self.b[0x6BA], self.b[0x6E2]
                        self.b[0x4000+y*96+x] = 0
                        self.b[0x6BA], self.b[0x6E2] = x+dx, y+dy
                        self.b[0x4000+(y+dy)*96+x+dx] = 1
        # Add a real room boundary for the existing map-readiness guard.
        for x in range(6, 20):
            self.b[0x4000+10*96+x] = 0x30
        self.b[0x4000+97] = 0
        self.b[0x6BA], self.b[0x6E2] = 10, 11
        self.b[0x1E6A9], self.b[0x1E6AA] = 10, 11
        self.b[0x1E6AB], self.b[0x1E6AC] = 12, 11
        self.b[0x4000+11*96+10] = 1
        self.lua.globals().joypad = self.lua.table_from({'set': set_pad})
        self.lua.globals().emu = self.lua.table_from({'framecount': lambda: self.frames, 'frameadvance': advance})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_treppen_sprinter_v1_7_6_monitor.lua').read_text(encoding='utf-8')
        script = script.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,').replace('MAX_ACTIONS = 3500,', 'MAX_ACTIONS = 1,')
        script = script.replace('RUN_RECORD = true,', 'RUN_RECORD = false,')
        with tempfile.TemporaryDirectory() as td:
            script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", 'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
            with chdir(LUA):
                state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(script+'\nreturn state')
            with next(Path(td).glob('monitor_*_trace.csv')).open(encoding='utf-8') as f:
                trace = list(csv.DictReader(f))
            verified = [r for r in trace if r['kind'] == 'heal_use']
            self.assertEqual(len(verified), 5)
            self.assertEqual(verified[-1]['kraftwasser'], '5')
            self.assertTrue(any(r['menu_cursor'] == '10' for r in trace))
        self.assertEqual(state.healing.used, 5)
        self.assertEqual(state.actions, 1)
        self.assertEqual(self.stock(), 5)
        field_keys = [key for screen, key in self.inputs if screen == 'field']
        self.assertEqual(field_keys[0], 'X')
        self.assertIn(field_keys[-1], ['Left', 'Right', 'Down', 'Up'])
        self.assertEqual(pad, {})


if __name__ == '__main__':
    unittest.main()
