"""Capsule observations stay separate from the four menu-controlled humans."""
from pathlib import Path
import csv
import tempfile
import unittest
from test_live_monitor import LUA, ROOT, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class CapsuleTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.core = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))

    def test_recorded_marks_show_capsule_levels_one_two_three(self):
        prefix = ROOT/'Lufia_RAM_Lab'
        paths = [prefix/f'monitor_20261109_205049_000_mark_{n}_WRAM.bin' for n in ['2857', '4598', '9815']]
        if not all(p.exists() for p in paths):
            self.skipTest('private marks unavailable')
        levels = []
        for p in paths:
            b = p.read_bytes()
            o = self.core.decode(lambda a: b[a])
            self.assertTrue(o.capsule.valid)
            self.assertEqual(o.capsule.ptr, 0x10DF)
            self.assertEqual(o.party_count, 4)
            self.assertEqual(len(o.party), 4)
            levels.append(o.capsule.level)
        self.assertEqual(levels, [1, 2, 3])

    def test_invalid_pointer_is_not_a_valid_companion(self):
        b = synthetic()
        b[0x11A4], b[0x10ED] = 1, 2
        put16(b, 0x1104, 30)
        self.assertFalse(self.core.decode(lambda a: b[a]).capsule.valid)

    def test_battle_pointer_is_checked_only_in_battle(self):
        b = synthetic()
        put16(b, 0xA88, 0x10DF)
        put16(b, 0xA6C, 0x10DF)
        b[0x11A4], b[0x10ED] = 1, 2
        put16(b, 0x1104, 30)
        self.assertFalse(self.core.decode(lambda a: b[a]).capsule.battle_record)
        b[0xA13] = 255
        self.assertTrue(self.core.decode(lambda a: b[a]).capsule.battle_record)

    def test_monitor_logs_companion_level_up_separately(self):
        b = synthetic()
        put16(b, 0xA88, 0x10DF)
        put16(b, 0xA6C, 0x10DF)
        b[0xA13], b[0x11A4], b[0x10ED] = 255, 1, 1
        put16(b, 0x1104, 30)
        path = LUA/'lufia_live_monitor.lua'
        module = self.lua.eval("function(s,p) return assert(load(s,'@'..p))() end")(
            path.read_text(encoding='utf-8'), path.as_posix())
        with tempfile.TemporaryDirectory() as td:
            monitor = module.new(self.lua.table_from({'read8': lambda a: b[a], 'frame': lambda: 10,
                'ui': False, 'output_dir': td}))
            monitor.tick(True)
            b[0x10ED] = 2
            monitor.tick(True)
            monitor.finish('test')
            with next(Path(td).glob('*trace.csv')).open(encoding='utf-8') as f:
                rows = list(csv.DictReader(f))
            events = [r for r in rows if r['kind'] == 'capsule_level_change_candidate']
            self.assertEqual(len(events), 1)
            self.assertEqual(events[0]['details'], '0:1:2')
            self.assertEqual(events[0]['capsule_level'], '2')


if __name__ == '__main__':
    unittest.main()
