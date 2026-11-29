"""Observed menu protocol and inventory conservation for Optimal (no emulator)."""
from contextlib import chdir
from pathlib import Path
import tempfile
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EquipmentTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.core = load((LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.module = load((LUA/'lufia_equipment.lua').read_text(encoding='utf-8'))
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
        put16(self.b, 0xA8D, (4 << 9) | 0x3F)
        self.screen = 'field'
        self.root = [1, 1]  # remembered main menu, not Tasche
        self.picker = [1, 1]
        self.command = 0
        self.command_rows = 5  # actual DE command-grid height from 09:36 captures
        self.member = 0
        self.global_index = 0
        self.global_after_cycle = None
        self.frames = self.epoch = 0
        self.held = None
        self.inputs = []
        self.events = []
        self.effect = 'normal'
        self.ignore_directions = False
        self.wrong_pointer = False
        self.on_frame = lambda: None
        self.render()
        ctx = self.lua.table_from({'read8': lambda a: self.b[a], 'observe': self.observe,
                                   'epoch': lambda: self.epoch, 'frame': self.frame,
                                   'emit': lambda k, d: self.events.append((k, d))})
        self.controller = self.module.new(ctx)

    def observe(self):
        return self.core.decode(lambda a: self.b[a])

    def render(self):
        self.b[0x6A] = 0x83 if self.screen == 'field' else 0x82
        self.b[0x562] = 0 if self.screen == 'field' else 0x30
        for slot, (columns, rows, xy) in enumerate([(2, 4, self.root), (2, 2, self.picker),
                                                   (1, self.command_rows, [0, self.command])]):
            self.b[0x14F1+slot], self.b[0x14F7+slot] = columns, rows
            self.b[0x14D9+slot], self.b[0x14EB+slot] = xy
        put16(self.b, 0x14A9, {'field': 0, 'root': 5, 'picker': 6, 'commands': 7}[self.screen])
        # DE captures prove this scratch index survives switching to picker 06.
        # It is refreshed by cursor input / confirmation, not by opening a grid.
        put16(self.b, 0x14B3, self.global_index)
        self.b[0x22] = self.member
        put16(self.b, 0x2A, 0xBAD+self.ids[(self.member+int(self.wrong_pointer)) % 4]*0xBE)

    def equip(self):
        if self.effect == 'unchanged':
            return
        index = (self.member+1) % 4 if self.effect == 'wrong_member' else self.member
        raw = int.from_bytes(self.b[0xA8D:0xA8F], 'little')
        qty = raw//512
        if qty == 0:
            return
        p = 0xBAD+self.ids[index]*0xBE
        put16(self.b, p+0x66, 0x3F)
        remaining = qty-(2 if self.effect == 'lost_item' else 1)
        put16(self.b, 0xA8D, (remaining << 9) | 0x3F if remaining else 0)

    def frame(self, buttons):
        self.frames += 1
        self.assertLess(self.frames, 7000, 'unbounded menu loop')
        key = next(iter(dict(buttons.items())), None)
        if key and key != self.held:
            self.inputs.append((self.screen, key))
            if key == 'X' and self.screen == 'field':
                self.screen = 'root'
            elif key == 'A':
                if self.screen == 'root':
                    self.assertEqual(self.root, [0, 3], 'selected wrong main-menu command')
                    self.global_index = self.root[0]+2*self.root[1]
                    self.screen = 'picker'
                elif self.screen == 'picker':
                    self.assertEqual(self.picker, [0, 0], 'selected wrong first character')
                    self.global_index = self.picker[0]+2*self.picker[1]
                    self.member = 0
                    self.screen = 'commands'
                elif self.screen == 'commands':
                    self.assertEqual(self.command, 1, 'confirmed ANLEGEN or ABLEGEN')
                    self.global_index = self.command
                    self.equip()
            elif key == 'B':
                self.screen = {'commands': 'root', 'picker': 'root', 'root': 'field'}.get(self.screen, self.screen)
            elif key == 'R' and self.screen == 'commands':
                self.member = (self.member+1) % 4
                if self.global_after_cycle is not None:
                    self.global_index = self.global_after_cycle
            elif not self.ignore_directions:
                dx = (key == 'Right')-(key == 'Left')
                dy = (key == 'Down')-(key == 'Up')
                if self.screen == 'root':
                    self.root = [max(0, min(1, self.root[0]+dx)), max(0, min(3, self.root[1]+dy))]
                    self.global_index = self.root[0]+2*self.root[1]
                elif self.screen == 'picker':
                    self.picker = [max(0, min(1, self.picker[0]+dx)), max(0, min(1, self.picker[1]+dy))]
                    self.global_index = self.picker[0]+2*self.picker[1]
                elif self.screen == 'commands':
                    self.command = max(0, min(self.command_rows-1, self.command+dy))
                    self.global_index = self.command
        self.held = key
        self.render()
        self.on_frame()

    def test_optimizes_all_four_members_and_returns_to_field(self):
        result, changes = self.controller.run(1)
        self.assertEqual((result, changes), ('optimized', 4))
        self.assertEqual(self.screen, 'field')
        self.assertEqual(self.observe().inventory[0x3F], None)
        self.assertTrue(all(c.equipment[1].id == 0x3F for c in self.observe().party.values()))
        self.assertEqual(sum(key == 'R' for _, key in self.inputs), 3)
        self.assertEqual(sum(k == 'equipment_checked' for k, _ in self.events), 4)
        self.assertFalse(self.controller.due(3))
        self.assertTrue(self.controller.due(4))

    def test_unchanged_slots_are_a_valid_check(self):
        self.effect = 'unchanged'
        self.assertEqual(self.controller.run(1), ('optimized', 0))
        self.assertEqual(self.screen, 'field')

    def test_recorded_german_picker_keeps_global_index_six_at_maxim(self):
        for name in ['monitor_20261111_091514_000_mark_049_WRAM.bin',
                     'monitor_20261111_091534_000_mark_022_WRAM.bin']:
            with self.subTest(snapshot=name):
                self.setUp()
                path = ROOT/'Lufia_RAM_Lab'/name
                if not path.exists():
                    self.skipTest('private DE equipment captures unavailable')
                raw = path.read_bytes()
                menu = self.module.menu(lambda a: raw[a])
                self.assertEqual((menu.cursor, menu.column, menu.row, menu.index), (6, 0, 0, 6))
                self.assertEqual(menu.selection_index, 0)
                self.picker = [menu.column, menu.row]
                self.root = [0, 3]
                self.global_index = menu.index
                self.render()
                self.assertEqual(self.controller.run(1), ('optimized', 4))
                self.assertIn(('picker', 'A'), self.inputs)
                self.assertEqual(self.screen, 'field')

    def test_remembered_optimal_uses_active_grid_after_character_cycle(self):
        self.global_after_cycle = 6
        self.assertEqual(self.controller.run(1), ('optimized', 4))
        self.assertEqual(sum(s == 'commands' and k == 'A' for s, k in self.inputs), 4)

    def test_recorded_german_five_row_equipment_menu_is_accepted(self):
        for name in ['monitor_20261111_093627_000_mark_100_WRAM.bin',
                     'monitor_20261111_093658_000_mark_121_WRAM.bin']:
            with self.subTest(snapshot=name):
                self.setUp()
                path = ROOT/'Lufia_RAM_Lab'/name
                if not path.exists():
                    self.skipTest('private DE command-grid captures unavailable')
                raw = path.read_bytes()
                menu = self.module.menu(lambda a: raw[a])
                self.assertEqual((menu.cursor, menu.columns, menu.rows), (7, 1, 5))
                self.assertEqual((menu.member, menu.ptr), (0, 0xBAD))
                self.assertEqual(menu.selection_index, 0)
                self.command_rows = menu.rows
                self.command = menu.selection_index
                self.render()
                self.assertEqual(self.controller.run(1), ('optimized', 4))
                self.assertEqual(sum(s == 'commands' and k == 'A' for s, k in self.inputs), 4)
                self.assertEqual(self.screen, 'field')

    def test_legacy_three_row_equipment_menu_still_works(self):
        self.command_rows = 3
        self.render()
        self.assertEqual(self.controller.run(1), ('optimized', 4))

    def test_unknown_command_grid_is_not_blindly_confirmed(self):
        self.command_rows = 4
        self.render()
        result, detail = self.controller.run(1)
        self.assertEqual(result, 'fault')
        self.assertIn('equipment_commands_missing', detail)
        self.assertNotIn(('commands', 'A'), self.inputs)

    def test_stale_global_optimal_index_does_not_authorize_wrong_command(self):
        self.root = [0, 3]
        self.picker = [0, 0]
        self.command = 2
        self.ignore_directions = True
        self.global_index = 1
        self.render()
        result, detail = self.controller.run(1)
        self.assertEqual(result, 'fault')
        self.assertIn('cursor_stalled', detail)
        self.assertNotIn(('commands', 'A'), self.inputs)

    def test_equipment_find_schedules_next_check(self):
        self.controller.run(1)
        self.controller.note_loot(self.lua.table_from({'kind': 'item', 'id': 0x108}), True)
        self.assertTrue(self.controller.due(1))

    def test_unreceived_or_consumable_find_does_not_schedule(self):
        self.controller.run(1)
        for kind, ident, received in [('item', 2, True), ('spell', 0x1D, True), ('item', 0x108, False)]:
            self.controller.note_loot(self.lua.table_from({'kind': kind, 'id': ident}), received)
            self.assertFalse(self.controller.due(1))

    def test_wrong_member_pointer_prevents_optimal_confirmation(self):
        self.wrong_pointer = True
        result, detail = self.controller.run(1)
        self.assertEqual(result, 'fault')
        self.assertIn('equipment_commands_missing', detail)
        self.assertNotIn(('commands', 'A'), self.inputs)

    def test_lost_item_and_wrong_member_are_detected(self):
        for effect, reason in [('lost_item', 'item_balance_changed'), ('wrong_member', 'wrong_member_equipped')]:
            with self.subTest(effect=effect):
                self.setUp()
                self.effect = effect
                self.assertEqual(self.controller.run(1), ('fault', reason))
                self.assertTrue(self.controller.disabled)

    def test_stalled_cursor_never_confirms_wrong_command(self):
        self.ignore_directions = True
        result, detail = self.controller.run(1)
        self.assertEqual(result, 'fault')
        self.assertIn('cursor_stalled', detail)
        self.assertNotIn(('root', 'A'), self.inputs)

    def test_manual_takeover_and_battle_stop_sending_inputs(self):
        for interruption in ['manual_takeover', 'battle_interrupted']:
            with self.subTest(interruption=interruption):
                self.setUp()
                def interrupt():
                    if interruption == 'manual_takeover':
                        self.epoch = 1
                    else:
                        self.b[0xA13] = 255
                self.on_frame = interrupt
                self.assertEqual(self.controller.run(1), ('interrupted', interruption))
                self.assertEqual(self.inputs, [])

    def test_refuses_menu_start_on_stair_trigger(self):
        self.b[0x6BA], self.b[0x6E2] = self.b[0x1E6AB], self.b[0x1E6AC]
        self.b[0x4000+96+5] = 1
        self.assertEqual(self.controller.run(1), ('skipped', 'field_not_ready'))
        self.assertEqual(self.inputs, [])

    def test_new_entry_runs_equipment_then_returns_to_floor_decision(self):
        self.b[0x4000+97] = 0
        self.b[0x6BA], self.b[0x6E2] = 10, 11
        self.b[0x1E6A9], self.b[0x1E6AA] = 10, 11
        self.b[0x1E6AB], self.b[0x1E6AC] = 15, 11
        self.b[0x4000+11*96+10] = 1
        for x in range(6, 20):
            self.b[0x4000+10*96+x] = 0x30
        pad = self.lua.table()
        def set_pad(buttons, port):
            nonlocal pad
            pad = buttons
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: self.b[a]})
        self.lua.globals().joypad = self.lua.table_from({'set': set_pad})
        self.lua.globals().emu = self.lua.table_from({'framecount': lambda: self.frames,
                                                    'frameadvance': lambda: self.frame(pad)})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        script = script.replace('TARGET_FLOOR = 99,', 'TARGET_FLOOR = 1,')
        script = script.replace('LOOT_TARGET_FLOOR = false,', 'LOOT_TARGET_FLOOR = true,')
        script = script.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
        script = script.replace('AUTO_HEAL = true,', 'AUTO_HEAL = false,').replace('RUN_RECORD = true,', 'RUN_RECORD = false,')
        with tempfile.TemporaryDirectory() as td:
            script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", 'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
            with chdir(LUA):
                state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(script+'\nreturn state')
        self.assertTrue(state.goal_complete)
        self.assertEqual(state.equipment.last_floor, 1)
        self.assertEqual(state.equipment.last, 'Optimal geprueft: 4 Slotwechsel')
        self.assertFalse(state.equipment.disabled)
        self.assertEqual(self.screen, 'field')
        self.assertEqual(dict(pad.items()), {})

    def test_absolute_floor_goal_is_calibrated_from_loaded_header(self):
        for start_floor in (16, 99):
            with self.subTest(start_floor=start_floor):
                self.setUp()
                self.b[0x1E696] = start_floor+1
                self.b[0x4000+97] = 0
                self.b[0x6BA], self.b[0x6E2] = 10, 11
                self.b[0x1E6A9], self.b[0x1E6AA] = 10, 11
                self.b[0x1E6AB], self.b[0x1E6AC] = 15, 11
                self.b[0x4000+11*96+10] = 1
                for x in range(6, 20):
                    self.b[0x4000+10*96+x] = 0x30
                self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: self.b[a]})
                self.lua.globals().joypad = self.lua.table_from({'set': lambda p, n: None})
                self.lua.globals().emu = self.lua.table_from({'framecount': lambda: self.frames,
                                                            'frameadvance': lambda: self.frame(self.lua.table())})
                self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
                script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
                script = script.replace('MAX_ACTIONS = 20000,', 'MAX_ACTIONS = 0,')
                script = script.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,').replace('RUN_RECORD = true,', 'RUN_RECORD = false,')
                with tempfile.TemporaryDirectory() as td:
                    script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", 'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
                    with chdir(LUA):
                        result = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
                            script+'\nreturn {state=state,stop_floor=CFG.TARGET_FLOOR}')
                self.assertEqual(result.state.start_dungeon_floor, start_floor)
                self.assertEqual(result.state.target_dungeon_floor, 99)
                self.assertEqual(result.stop_floor, 99-start_floor+1)
                self.assertEqual(self.inputs, [])
