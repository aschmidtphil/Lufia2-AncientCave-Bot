"""Exercise controller interruptions, not an assumed German RAM validation."""
from contextlib import chdir
from pathlib import Path
import tempfile
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class ChestInterruptionTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.b = synthetic()
        self.pads = []
        self.frames = 0
        self.on_frame = lambda: None
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: self.b[a]})
        self.lua.globals().joypad = self.lua.table_from({'set': lambda p, n: self.pads.append(dict(p.items()))})
        self.lua.globals().emu = self.lua.table_from({'framecount': lambda: self.frames, 'frameadvance': self.advance})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        self.text = (LUA/'lufia_treppen_sprinter_v1_7_5_monitor.lua').read_text(encoding='utf-8')
        self.text = self.text.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
        prefix = self.text.split('-- Read-only diagnostics reuse', 1)[0]
        self.api = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
            prefix + '\nreturn {move=do_move,state=state,dirs=DIRS,blocked=edge_is_blocked,clear=clear_soft_blocks}')

    def advance(self):
        self.frames += 1
        self.on_frame()

    def move_right(self):
        return self.api.move(self.api.dirs[2], 5, 1)

    def test_item_notice_blocks_even_with_normal_field_text_and_service(self):
        self.b[0x622] = 0x21
        self.assertEqual(self.move_right(), 'paused')
        self.assertEqual(self.pads, [])

    def test_notice_starting_during_motion_aborts_before_wall_classification(self):
        def notice():
            self.b[0x622] = 0x21
        self.on_frame = notice
        self.assertEqual(self.move_right(), 'paused')
        self.assertEqual(self.frames, 1)

    def test_notice_starting_during_neutral_wait_aborts_next_motion_pulse(self):
        def notice():
            if self.pads and not self.pads[-1]:
                self.b[0x622] = 0x21
        self.on_frame = notice
        self.assertEqual(self.move_right(), 'paused')
        first_neutral = next(i for i, p in enumerate(self.pads) if not p)
        self.assertTrue(all(not p for p in self.pads[first_neutral:]))

    def test_chest_mask_change_aborts_without_new_actor_flag(self):
        self.on_frame = lambda: self.b.__setitem__(0x1E733, 8)
        self.assertEqual(self.move_right(), 'paused')
        self.assertEqual(self.frames, 1)

    def test_manual_takeover_discards_command_planned_at_old_position(self):
        self.api.state.manual_pause = True
        def resume():
            if self.frames == 2:
                self.b[0x6BA] = 10
                self.api.state.manual_pause = False
        self.on_frame = resume
        self.assertEqual(self.move_right(), 'paused')
        self.assertTrue(all(not p for p in self.pads))
        self.assertEqual(self.b[0x6BA], 10)

    def test_temporary_block_expires_but_confirmed_wall_does_not(self):
        self.api.state.soft_blocked['97/Right'] = 120
        self.api.state.blocked['97/Left'] = True
        self.assertTrue(self.api.blocked(1, 1, self.api.dirs[2]))
        self.api.state.framecount = 121
        self.assertFalse(self.api.blocked(1, 1, self.api.dirs[2]))
        self.assertTrue(self.api.blocked(1, 1, self.api.dirs[4]))

    def test_takeover_during_grass_turn_does_not_send_stale_cut_or_movement(self):
        self.b[0x4000 + 98] = 8
        def takeover():
            if self.frames == 1:
                self.api.state.manual_pause = True
            elif self.frames == 2:
                self.api.state.manual_pause = False
        self.on_frame = takeover
        self.assertEqual(self.move_right(), 'paused')
        self.assertEqual(self.pads[0], {'Right': True})
        self.assertTrue(all(not p for p in self.pads[1:]))

    def test_interaction_clears_temporary_memory_only(self):
        self.api.state.soft_blocked['97/Right'] = 120
        self.api.state.edgefails['97/Right'] = 1
        self.api.state.blocked['97/Left'] = True
        self.api.clear()
        self.assertFalse(self.api.blocked(1, 1, self.api.dirs[2]))
        self.assertIsNone(self.api.state.edgefails['97/Right'])
        self.assertTrue(self.api.blocked(1, 1, self.api.dirs[4]))

    def test_monitor_exposes_notice_candidate_and_raw_flags(self):
        core = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.b[0x622] = 0x21
        observed = core.decode(lambda a: self.b[a])
        self.assertEqual(observed.phase, 'interaction_candidate')
        self.assertEqual(observed.actor_flags, 0x21)

    def test_frozen_player_on_recorded_map_creates_no_permanent_floor_wall(self):
        captures = sorted((ROOT/'Lufia_RAM_Lab').glob('*WRAM_7E7F_full.bin'))
        if not captures:
            self.skipTest('private captures unavailable')
        self.b = bytearray(captures[0].read_bytes())
        self.b[0x622] &= 0xFE
        self.on_frame = lambda: None  # Model the input lock: valid floor, no motion.
        script = self.text.replace('MAX_ACTIONS = 3500,', 'MAX_ACTIONS = 1,')
        script = script.replace('RUN_RECORD = true,', 'RUN_RECORD = false,')
        with tempfile.TemporaryDirectory() as td:
            script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", 'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
            with chdir(LUA):
                state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(script+'\nreturn state')
        self.assertTrue(any(p for p in self.pads))
        self.assertEqual(dict(state.blocked.items()), {})
        self.assertEqual(len(dict(state.soft_blocked.items())), 1)
        self.assertFalse(any(p.get('A') for p in self.pads))


if __name__ == '__main__':
    unittest.main()
