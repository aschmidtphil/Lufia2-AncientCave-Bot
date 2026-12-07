"""Ring/jewel equip protocol (US-decomp menu model) and ROM item data. No emulator."""
from pathlib import Path
import unittest

from test_live_monitor import LUA, LuaRuntime, put16, synthetic

import os
# DE-ROM nur lokal (nie im Repository): LUFIA_ROM oder Standardpfad im Benutzerordner.
DE_ROM = Path(os.environ.get('LUFIA_ROM') or Path.home()/'Desktop'/'BizHawk'/'SNES'/'Lufia (Germany).sfc')
LIST_BASE = 0x2000
STATS = ('atp', 'dfp', 'str', 'agl', 'int', 'gut', 'mgr')


@unittest.skipUnless(LuaRuntime, 'lupa required')
class AccessoryTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.core = load((LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.module = load((LUA/'lufia_equipment.lua').read_text(encoding='utf-8'))
        self.data = load((LUA/'lufia_item_data.lua').read_text(encoding='utf-8'))
        self.b = synthetic()
        self.ids = [0, 5, 1, 3]
        self.b[0xA7A] = 4
        for i, ident in enumerate(self.ids):
            p = 0xBAD+ident*0xBE
            self.b[0xA7B+i] = ident
            put16(self.b, 0xA80+2*i, p)
            put16(self.b, p+0x11, 60)
            put16(self.b, p+0x25, 60)
            self.b[p+0x0E] = 4
            self.b[p+0x96:p+0xBA] = b'\xff'*36
        # Synthetic records: slot, member mask, stats, cursed.
        self.records = {
            0x149: (5, 0x7F, {'atp': 20}, False),      # Muscle ring
            0x14B: (5, 0x7F, {'atp': 30}, False),      # synthetic stronger ring
            0x14C: (5, 0x12, {'int': 10, 'mgr': 20}, False),  # Witch ring, Selan/Tia only
            0x189: (6, 0x7F, {'atp': 20, 'dfp': 20, 'str': 20, 'mgr': 20}, False),  # Gold eye
            0x17D: (6, 0x7F, {'atp': 120}, True),      # cursed Evil jewel
            0x03F: (2, 0x7F, {'dfp': 5}, False),
        }
        self.items = self.lua.table()
        for ident, (slot, mask, stats, cursed) in self.records.items():
            st = self.lua.table_from({k: stats.get(k, 0) for k in STATS})
            self.items[ident] = self.lua.table_from({'id': ident, 'slot': slot, 'kind': 1 << (slot-1),
                                                     'members': mask, 'stats': st, 'ip': 0, 'cursed': cursed})
        self.set_inventory([(0x149, 1), (0x189, 1)])
        self.screen = 'field'
        self.root = [0, 3]
        self.picker = [0, 0]
        self.command = 1
        self.member = 0
        self.slot_row = 0
        self.item_row = 0
        self.list_rows = []
        self.frames = self.epoch = 0
        self.held = None
        self.inputs = []
        self.events = []
        self.slot_rows = 6
        self.action_row_override = None
        self.preview_lag = False
        self.equip_effect = 'normal'
        self.render()
        self.make_controller()

    def make_controller(self, plan=True):
        def accessory_plan(o, i):
            return self.data.plan_member(self.items, o, i)
        ctx = {'read8': lambda a: self.b[a], 'observe': self.observe,
               'epoch': lambda: self.epoch, 'frame': self.frame,
               'emit': lambda k, d: self.events.append((k, d))}
        if plan:
            ctx['accessory_plan'] = accessory_plan
        self.controller = self.module.new(self.lua.table_from(ctx))

    def set_inventory(self, entries):
        for slot in range(96):
            put16(self.b, 0xA8D+2*slot, 0)
        for slot, (ident, qty) in enumerate(entries):
            put16(self.b, 0xA8D+2*slot, (qty << 9) | ident)

    def observe(self):
        return self.core.decode(lambda a: self.b[a])

    def ptr(self, index):
        return 0xBAD+self.ids[index]*0xBE

    def equipped(self, index, slot):
        p = self.ptr(index)+0x66+2*(slot-1)
        return int.from_bytes(self.b[p:p+2], 'little') % 512

    def build_list(self):
        kind_slot = self.slot_row+1
        self.list_rows = []
        for off in range(0, 192, 2):
            raw = int.from_bytes(self.b[0xA8D+off:0xA8F+off], 'little')
            ident = raw % 512
            if raw//512 and ident in self.records and self.records[ident][0] == kind_slot:
                self.list_rows.append(off)

    def render(self):
        self.b[0x6A] = 0x83 if self.screen == 'field' else 0x82
        self.b[0x562] = 0 if self.screen == 'field' else 0x30
        visible = max(1, min(5, len(self.list_rows)))
        grids = [(2, 4, self.root), (2, 2, self.picker), (1, 5, [0, self.command]),
                 (1, self.slot_rows, [0, self.slot_row]), (1, visible, [0, self.item_row])]
        for slot, (columns, rows, xy) in enumerate(grids):
            self.b[0x14F1+slot], self.b[0x14F7+slot] = columns, rows
            self.b[0x14D9+slot], self.b[0x14EB+slot] = xy
        if self.action_row_override is not None and self.screen in ('slots', 'items'):
            self.b[0x14ED] = self.action_row_override
        cursor = {'field': 0, 'root': 5, 'picker': 6, 'commands': 7, 'slots': 8, 'items': 9}[self.screen]
        put16(self.b, 0x14A9, cursor)
        self.b[0x22] = self.member
        put16(self.b, 0x2A, self.ptr(self.member))
        put16(self.b, 0x14B5, 0)
        put16(self.b, 0xFC, LIST_BASE)
        self.b[0xFE] = 0x7E
        for k, off in enumerate(self.list_rows+[0xFFFF]):
            put16(self.b, LIST_BASE+2*k, off)
            if off != 0xFFFF:
                self.b[0x9CF0+2*k] = 0x20 if self.wearable(off) else 0x24
        put16(self.b, 0x14B9, len(self.list_rows))
        if self.screen == 'items' and self.list_rows and not self.preview_lag:
            off = self.list_rows[self.item_row]
            put16(self.b, 0xA06, int.from_bytes(self.b[0xA8D+off:0xA8F+off], 'little') % 512)

    def wearable(self, off):
        ident = int.from_bytes(self.b[0xA8D+off:0xA8F+off], 'little') % 512
        return bool(self.records[ident][1] >> self.ids[self.member] & 1)

    def equip_selected(self):
        off = self.list_rows[self.item_row]
        raw = int.from_bytes(self.b[0xA8D+off:0xA8F+off], 'little')
        new = raw % 512
        slot = self.slot_row+1
        p = self.ptr(self.member)+0x66+2*(slot-1)
        if self.equip_effect == 'wrong_slot':
            p = self.ptr(self.member)+0x66+2*(slot-2)
        old = int.from_bytes(self.b[p:p+2], 'little') % 512
        put16(self.b, p, new)
        qty = raw//512-1
        put16(self.b, 0xA8D+off, (qty << 9) | new if qty else 0)
        if old:
            free = next(o for o in range(0, 192, 2) if int.from_bytes(self.b[0xA8D+o:0xA8F+o], 'little') == 0)
            put16(self.b, 0xA8D+free, (1 << 9) | old)

    def frame(self, buttons):
        self.frames += 1
        self.assertLess(self.frames, 20000, 'unbounded menu loop')
        key = next(iter(dict(buttons.items())), None)
        if key and key != self.held:
            self.inputs.append((self.screen, key))
            s = self.screen
            if key == 'X' and s == 'field':
                self.screen = 'root'
            elif key == 'A':
                if s == 'root':
                    self.screen = 'picker'
                elif s == 'picker':
                    self.member = 0
                    self.screen = 'commands'
                elif s == 'commands':
                    if self.command == 1:
                        pass  # Optimal: nothing to change in this fixture
                    elif self.command == 0:
                        self.slot_row = 0
                        self.screen = 'slots'
                    else:
                        raise AssertionError('confirmed REMOVE/DISCARD command')
                elif s == 'slots':
                    self.build_list()
                    self.item_row = 0
                    self.screen = 'items'
                elif s == 'items':
                    if self.slot_row < 4:
                        raise AssertionError('changed a non-accessory slot')
                    self.equip_selected()
                    self.list_rows = []
                    self.screen = 'slots'
            elif key == 'B':
                self.screen = {'items': 'slots', 'slots': 'commands', 'commands': 'root',
                               'picker': 'root', 'root': 'field'}.get(s, s)
                if s == 'items':
                    self.list_rows = []
            elif key == 'R' and s == 'commands':
                self.member = (self.member+1) % 4
            else:
                dy = (key == 'Down')-(key == 'Up')
                dx = (key == 'Right')-(key == 'Left')
                if s == 'root':
                    self.root = [max(0, min(1, self.root[0]+dx)), max(0, min(3, self.root[1]+dy))]
                elif s == 'commands':
                    self.command = max(0, min(4, self.command+dy))
                elif s == 'slots':
                    self.slot_row = max(0, min(self.slot_rows-1, self.slot_row+dy))
                elif s == 'items':
                    self.item_row = max(0, min(len(self.list_rows)-1, self.item_row+dy))
        self.held = key
        self.render()

    def test_first_member_gets_best_ring_and_jewel(self):
        result, changes = self.controller.run(1)
        self.assertEqual(result, 'optimized')
        self.assertEqual(changes, 2)
        self.assertEqual((self.equipped(0, 5), self.equipped(0, 6)), (0x149, 0x189))
        self.assertEqual([self.equipped(i, 5) for i in (1, 2, 3)], [0, 0, 0])
        inv = self.observe().inventory
        self.assertEqual((inv[0x149], inv[0x189]), (None, None))
        self.assertEqual(self.screen, 'field')
        self.assertEqual(sum(k == 'accessory_equipped' for k, _ in self.events), 2)
        self.assertNotIn(('commands', 'A'), [(s, k) for s, k in self.inputs if s == 'commands' and self.command > 1])

    def test_better_jewel_replaces_and_old_one_returns_to_inventory(self):
        p = self.ptr(0)+0x66+2*5
        put16(self.b, p, 0x189)  # Gold eye equipped, Muscle ring in bag only
        self.set_inventory([(0x149, 1)])
        self.assertEqual(self.controller.run(1), ('optimized', 1))
        self.assertEqual((self.equipped(0, 5), self.equipped(0, 6)), (0x149, 0x189))

    def test_member_mask_restricts_witch_ring_to_selan(self):
        self.set_inventory([(0x14C, 1)])
        self.assertEqual(self.controller.run(1), ('optimized', 1))
        self.assertEqual([self.equipped(i, 5) for i in range(4)], [0, 0, 0x14C, 0])

    def test_cursed_jewel_is_never_planned(self):
        self.set_inventory([(0x17D, 1)])
        self.assertEqual(self.controller.run(1), ('optimized', 0))
        self.assertNotIn(('slots', 'A'), self.inputs)
        self.assertEqual(self.observe().inventory[0x17D], 1)

    def test_cursed_equipped_jewel_is_never_removed(self):
        put16(self.b, self.ptr(0)+0x66+2*5, 0x17D)
        o = self.observe()
        change = self.data.plan_member(self.items, o, 1)
        self.assertEqual(change.slot, 5)  # ring slot only; jewel slot stays cursed

    def test_unknown_slot_picker_geometry_backs_out_without_item_change(self):
        self.slot_rows = 5
        result, _ = self.controller.run(1)
        self.assertEqual(result, 'optimized')
        self.assertTrue(any(k == 'accessory_fault' and 'accessory_slot_picker_missing' in d for k, d in self.events))
        self.assertNotIn(('items', 'A'), self.inputs)
        self.assertEqual(self.observe().inventory[0x149], 1)
        self.assertEqual(self.screen, 'field')
        # Disabled for the rest of the session, Optimal continues for other members.
        self.assertEqual(sum(k == 'equipment_checked' for k, _ in self.events), 4)

    def test_non_equip_action_row_blocks_slot_confirmation(self):
        self.action_row_override = 4  # DISCARD row in the US command list
        result, _ = self.controller.run(1)
        self.assertEqual(result, 'optimized')
        self.assertNotIn(('slots', 'A'), self.inputs)
        self.assertEqual(self.observe().inventory[0x149], 1)

    def test_stale_preview_prevents_final_confirmation(self):
        self.preview_lag = True
        put16(self.b, 0xA06, 0x03F)
        self.controller.run(1)
        self.assertNotIn(('items', 'A'), self.inputs)
        self.assertTrue(any(k == 'accessory_fault' and 'preview' in d for k, d in self.events))
        self.assertEqual(self.observe().inventory[0x149], 1)

    def test_wrong_slot_after_confirmation_is_a_hard_stop(self):
        self.equip_effect = 'wrong_slot'
        result, detail = self.controller.run(1)
        self.assertEqual(result, 'fault')
        self.assertIn('accessory_not_equipped', detail)

    def test_without_plan_function_behaviour_is_unchanged(self):
        self.make_controller(plan=False)
        self.assertEqual(self.controller.run(1), ('optimized', 0))
        self.assertNotIn(('slots', 'A'), self.inputs)
        self.assertFalse(any(s == 'commands' and k == 'Up' for s, k in self.inputs))

    def test_empty_inventory_skips_menu_at_run_start(self):
        self.set_inventory([])
        self.assertEqual(self.controller.run(1), ('skipped', 'no_equipment_in_inventory'))
        self.assertEqual(self.inputs, [])
        self.assertFalse(self.controller.due(2))  # periodic check waits for interval or loot

    def test_stronger_ring_goes_to_member_without_ring_instead_of_small_swap(self):
        put16(self.b, self.ptr(0)+0x66+2*4, 0x149)  # Maxim already wears the Muscle ring
        self.set_inventory([(0x14B, 1)])
        o = self.observe()
        self.assertEqual(self.data.plan_member(self.items, o, 1), (None, 'no_better_accessory'))
        self.assertEqual(self.data.plan_member(self.items, o, 2).to, 0x14B)
        self.assertEqual(self.controller.run(1), ('optimized', 1))
        self.assertEqual([self.equipped(i, 5) for i in range(4)], [0x149, 0x14B, 0, 0])

    def test_two_rings_are_spread_over_the_team(self):
        self.set_inventory([(0x149, 2), (0x189, 1)])
        self.assertEqual(self.controller.run(1), ('optimized', 3))
        self.assertEqual([self.equipped(i, 5) for i in range(4)], [0x149, 0x149, 0, 0])

    def test_swap_accepts_preview_still_showing_worn_item(self):
        # DE 14.11. (mark 44237): 0A06 still holds the worn ring while the row shows the new one.
        put16(self.b, self.ptr(0)+0x66+2*4, 0x149)
        for i in (1, 2, 3):
            put16(self.b, self.ptr(i)+0x66+2*4, 0x14B)
        self.set_inventory([(0x14B, 1)])
        self.preview_lag = True
        put16(self.b, 0xA06, 0x149)
        self.assertEqual(self.controller.run(1), ('optimized', 1))
        self.assertEqual(self.equipped(0, 5), 0x14B)
        self.assertFalse(any(k == 'accessory_fault' for k, _ in self.events))

    def test_row_list_must_match_game_count(self):
        self.screen = 'items'
        self.slot_row = 4
        self.build_list()
        self.render()
        rows = self.module.equipment_rows(lambda a: self.b[a])
        self.assertEqual([r.id for r in rows.values()], [0x149])
        put16(self.b, 0x14B9, 2)
        self.assertEqual(self.module.equipment_rows(lambda a: self.b[a]), (None, 'row_count_mismatch'))


@unittest.skipUnless(LuaRuntime and DE_ROM.exists(), 'private German ROM unavailable')
class GermanRomItemDataTests(unittest.TestCase):
    """Local only: parses the user's German ROM; nothing is copied or published."""

    def setUp(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        load = lua.eval('function(s) return assert(load(s))() end')
        self.data = load((LUA/'lufia_item_data.lua').read_text(encoding='utf-8'))
        rom = DE_ROM.read_bytes()
        self.items = self.data.parse(lambda o: rom[o])

    def test_known_rings_and_jewels(self):
        gold, evil, witch, mind = (self.items[i] for i in (0x189, 0x17D, 0x14C, 0x15C))
        self.assertEqual((gold.slot, gold.cursed, gold.stats.atp, gold.stats.mgr), (6, False, 20, 20))
        self.assertEqual((evil.slot, evil.cursed), (6, True))
        self.assertEqual((witch.slot, witch.members), (5, 0x12))
        self.assertEqual((mind.stats.int, mind.ip), (40, 91))

    def test_consumables_have_no_slot(self):
        for ident in (2, 3, 4, 5, 6, 7, 8, 9):
            self.assertEqual(self.items[ident].kind, 0)


@unittest.skipUnless(LuaRuntime and DE_ROM.exists(), 'private German ROM unavailable')
class EquipmentValuationTests(unittest.TestCase):
    """Automatic chest value from ROM stats + IP (local German ROM only)."""

    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.data = load((LUA/'lufia_item_data.lua').read_text(encoding='utf-8'))
        self.values = load((LUA/'lufia_loot_values.lua').read_text(encoding='utf-8'))
        rom = DE_ROM.read_bytes()
        self.items = self.data.parse(lambda o: rom[o])
        self.cfg = self.values.equipment_valuation

    def obs(self, members, inventory=None):
        party = []
        for cid, equip in members:
            eq = [self.lua.table_from({'id': equip.get(slot, 0)}) for slot in range(1, 7)]
            party.append(self.lua.table_from({'id': cid, 'valid': True, 'healing_spells': self.lua.table(),
                                              'equipment': self.lua.table_from(eq)}))
        return self.lua.table_from({'party': self.lua.table_from(party),
                                    'inventory': self.lua.table_from(inventory or {})})

    def value(self, o, ident):
        return self.data.equipment_value(self.items, o, ident, self.cfg)

    def test_fingerprint_matches_german_rom(self):
        self.assertTrue(self.data.fingerprint(self.items))

    def test_dekar_blade_first_copy_then_duplicate(self):
        party = [(0, {}), (5, {}), (1, {}), (3, {})]
        self.assertEqual(self.value(self.obs(party), 0x054), (600, 'override_first'))  # 01.12.: 600
        self.assertEqual(self.value(self.obs(party, {0x054: 1}), 0x054), (2, 'override_owned'))
        self.assertEqual(self.value(self.obs([(0, {}), (1, {}), (3, {})]), 0x054), (2, 'no_wearer_in_party'))

    def test_frypan_is_worth_little_and_nothing_once_better_equipped(self):
        low, why = self.value(self.obs([(1, {})]), 0x037)
        self.assertLess(low, 15)
        self.assertEqual(self.value(self.obs([(1, {1: 0x198})]), 0x037), (2, 'no_upgrade'))

    def test_gold_eye_counts_stats_and_ip(self):
        v, why = self.value(self.obs([(0, {})]), 0x189)
        stats_only = dict(self.cfg.items()); stats_only['ip_weight'] = 0
        v2, _ = self.data.equipment_value(self.items, self.obs([(0, {})]), 0x189, self.lua.table_from(stats_only))
        self.assertGreater(v, v2)
        self.assertEqual(why, 'upgrade_for_0')

    def test_cursed_jewel_is_never_valuable(self):
        self.assertEqual(self.value(self.obs([(0, {})]), 0x17D), (2, 'cursed'))
