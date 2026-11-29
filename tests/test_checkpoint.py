"""29.11.: Speicherstand in der Tiefe (checkpoint_maybe aus der Startdatei, mit Platzhaltern).

Lauf 230426 erreichte Etage 40 und 50 ohne Speicherstand: die Funktion nutzte ein Modul, das an ihrer
Stelle in der Datei noch nicht definiert war; der Fehler wurde still abgefangen.
"""
import tempfile
import unittest
from pathlib import Path

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class CheckpointTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        body = script.split('local function checkpoint_maybe()', 1)[1].split('local function record_floor(reason)', 1)[0]
        self.td = tempfile.TemporaryDirectory()
        self.prefix = (Path(self.td.name)/'Etage').as_posix()
        self.events, self.saves = [], []
        g = self.lua.globals()
        g.EMIT = lambda k, d: self.events.append((k, d))

        def save(path):
            self.saves.append(path)
            Path(path).write_text('state', encoding='utf-8')
        g.SAVE = save
        prelude = f"""
local CFG={{CHECKPOINT_FROM=40,CHECKPOINT_EVERY=10,CHECKPOINT_MIN_HP=0.6,CHECKPOINT_PREFIX=[[{self.prefix}]]}}
local state={{floor=1,start_dungeon_floor=40}}
local savestate={{save=SAVE}}
local function r() return 41 end
local function record_event(k,d) EMIT(k,d) end
local function log() end
local function checkpoint_maybe()"""
        self.api = self.lua.execute(prelude + body + "\nreturn {state=state,run=checkpoint_maybe}")

    def tearDown(self):
        self.td.cleanup()

    def party(self, *hp):
        t = self.lua.table_from
        return t({'party_valid': True, 'battle': False, 'capsule': t({'id': 5, 'form': 2}),
                  'party': t([t({'hp': h, 'max_hp': 100, 'status': 0}) for h in hp])})

    def test_saves_on_floor_40_once_with_meta(self):
        o = self.party(80, 90, 70, 100)
        self.api.state.decode = lambda: o
        self.api.run()
        self.api.run()                                     # zweites Mal auf derselben Etage: nichts
        self.assertEqual(self.saves, [self.prefix+'40.State'])
        meta = Path(self.prefix+'40.State.txt').read_text(encoding='utf-8')
        self.assertIn('floor=40', meta)
        self.assertIn('floor_raw=41', meta)
        self.assertIn('capsule=5:2', meta)
        self.assertEqual(self.events[-1][0], 'checkpoint_saved')

    def test_skips_with_fallen_member_or_low_hp_and_other_floors(self):
        self.api.state.decode = lambda: self.party(80, 0, 70, 100)
        self.api.run()
        self.assertEqual(self.saves, [])
        self.assertIn('reason=health', self.events[-1][1])
        self.api.state.floor = 3                           # Etage 42: kein Speicherpunkt
        self.api.state.decode = lambda: self.party(100, 100, 100, 100)
        self.api.run()
        self.assertEqual(self.saves, [])
        self.api.state.floor = 11                          # Etage 50
        self.api.run()
        self.assertEqual(self.saves, [self.prefix+'50.State'])

    def test_bot_sets_decoder_after_monitor_module(self):
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        fn = script.split('local function checkpoint_maybe()', 1)[1].split('local function record_floor(reason)', 1)[0]
        code = '\n'.join(line.split('--', 1)[0] for line in fn.splitlines())
        self.assertNotIn('monitor_module', code)
        self.assertIn('state.decode=function() return monitor_module.core.decode(r) end', script)


if __name__ == '__main__':
    unittest.main()
