"""Lernrekorder (15.11.): erkennt Tastenkombinationen und speichert danach WRAM-Abbilder."""
import tempfile
import unittest
from pathlib import Path

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BattleLearnTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.module = load((LUA/'lufia_battle_learn.lua').read_text(encoding='utf-8'))
        self.tmp = tempfile.TemporaryDirectory()
        self.pad = {}
        self.frame = 0
        self.ram = bytearray(0x20000)
        self.events = []
        ctx = {'read8': lambda a: self.ram[a], 'root': Path(self.tmp.name).as_posix()+'/',
               'joypad': lambda: self.lua.table_from(self.pad),
               'framecount': lambda: self.frame,
               'observe': lambda: self.lua.table_from({'phase': 'battle', 'battle': True}),
               'emit': lambda k, d: self.events.append((k, d))}
        self.rec = self.module.new(self.lua.table_from(ctx), self.lua.table_from({'settle_frames': 5}))

    def tearDown(self):
        self.rec.close()
        self.tmp.cleanup()

    def run_frames(self, n, pad=None):
        for _ in range(n):
            self.pad = pad or {}
            self.frame += 1
            self.rec.tick()

    def rows(self):
        csv = next(Path(self.tmp.name).glob('battle_learn_*.csv'))
        return [line.split(',') for line in csv.read_text().splitlines()[1:]]

    def test_hold_up_then_a_is_one_labelled_chord(self):
        self.run_frames(2)
        self.run_frames(4, {'Up': True})
        self.ram[0x1234] = 7
        self.run_frames(3, {'Up': True, 'A': True})
        self.run_frames(10)
        rows = self.rows()
        self.assertEqual([r[2] for r in rows], ['start', 'Up+A'])
        data = next(Path(self.tmp.name).glob('battle_learn_*.bin')).read_bytes()
        self.assertEqual(len(data), 2*0x20000)
        self.assertEqual(data[0x20000+0x1234], 7)
        self.assertEqual(data[0x1234], 0)

    def test_quick_sequence_before_settling_keeps_all_presses(self):
        self.run_frames(1)
        self.run_frames(2, {'A': True})
        self.run_frames(2)
        self.run_frames(2, {'L': True})
        self.run_frames(2)
        self.run_frames(2, {'A': True})
        self.run_frames(10)
        self.assertEqual(self.rows()[-1][2], 'A > L > A')
        self.assertTrue(any(k == 'learn_snapshot' for k, _ in self.events))
