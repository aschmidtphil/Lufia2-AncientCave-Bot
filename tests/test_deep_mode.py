"""02.12.2026 [Nutzer]: Tiefenmodus ab Etage 70 - jeder Kampf kann das Ende sein (CFG.DEEP_FROM, loot deep)."""
import os
import unittest

from test_live_monitor import LUA, LuaRuntime
import test_treasure_multi as ttm
from test_enemy_motion import room_map, replay, LEFT, RIGHT

EXPORT = """
if __ROUTE_REPLAY then
    return {dodge_decide=dodge_decide,deep_mode=deep_mode,dungeon_floor_now=dungeon_floor_now,
        choose_hunt=choose_hunt,scan_doors=scan_doors,scan_bounds=scan_bounds,state=state,CFG=CFG,DIRS=DIRS}
end
"""


@unittest.skipUnless(LuaRuntime, 'lupa required')
class DeepLootTests(unittest.TestCase):
    setUp = ttm.TreasureRoomTests.setUp
    chests = ttm.TreasureRoomTests.chests
    party = ttm.TreasureRoomTests.party

    def why(self, floor, enemies_on):
        o = self.party(spells=(0x19, 0x1D), equipment=(0x045,), inventory={0x054: 1})
        o.phase, o.party_valid, o.chests_valid = 'field_candidate', True, True
        o.x, o.y, o.sx, o.sy, o.floor_raw, o.signature, o.loot_floor = 30, 40, 40, 40, floor + 1, 'sig', floor
        o.chests = self.chests([(32, 40)])
        route = self.t({'path': self.t([self.t({'dx': 1, 'dy': 0})]), 'detour': 4, 'near': 0, 'enemies_near': 0,
                        'on': enemies_on, 'enemies_on': enemies_on, 'enemies_on_to': enemies_on,
                        'steps': 3, 'x': 32, 'y': 41})
        a = self.t({'direct': 10, 'x': 30, 'y': 40, 'signature': 'sig', 'floor_raw': floor + 1,
                    'chests': self.t({0: route})})
        mem = self.t({})
        self.loot.choose(o, a, mem, self.values)
        return mem.why[0], mem.deep

    def test_deep_skips_chest_with_enemy_on_route(self):
        self.assertEqual(self.why(75, 1), ('deep_enemies', True))

    def test_deep_takes_free_chest(self):
        why, deep = self.why(75, 0)
        self.assertTrue(deep)
        self.assertNotIn(why, ('deep_enemies', 'enemies_on_route', 'detour'))

    def test_shallow_unchanged(self):
        why, deep = self.why(40, 1)
        self.assertFalse(deep)
        self.assertNotEqual(why, 'deep_enemies')


@unittest.skipUnless(LuaRuntime, 'lupa required')
class DeepBotTests(unittest.TestCase):
    def setUp(self):
        self.b = room_map()
        lua = LuaRuntime(unpack_returned_tuples=True)
        g = lua.globals()
        b = self.b
        g.memory = lua.table_from({'read_u8': lambda a, d: b[a]})
        g.joypad = lua.table_from({'set': lambda p, n: None})
        g.emu = lua.table_from({'framecount': lambda: 0, 'frameadvance': lambda: None})
        g.console = lua.table_from({'log': lambda s: None})
        g['__ROUTE_REPLAY'] = True
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        script = script.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
        script = script.replace('RUN_RECORD = true,', 'RUN_RECORD = false,')
        script = script.replace(replay.HOOK, EXPORT + replay.HOOK, 1)
        cwd = os.getcwd()
        os.chdir(LUA)
        try:
            self.bot = lua.eval("function(s) return assert(load(s,'main'))() end")(script)
        finally:
            os.chdir(cwd)
        self.bot.CFG.EDGE_WALLS = False
        self.bot.CFG.TOP_EDGE_LOCAL_EXTENSIONS = False
        self.bot.scan_doors()
        self.bot.scan_bounds()
        self.lua = lua
        self.right = [d for d in self.bot.DIRS.values() if d.name == 'Right'][0]

    def set_floor(self, start, floor=1):
        self.bot.state.start_dungeon_floor = start
        self.bot.state.floor = floor

    def test_deep_mode_uses_real_dungeon_floor(self):
        self.bot.CFG.DEEP_FROM = 70
        self.set_floor(1, 69)
        self.assertFalse(self.bot.deep_mode())
        self.set_floor(1, 70)
        self.assertTrue(self.bot.deep_mode())
        self.set_floor(70, 1)                       # Start vom Speicherstand Etage 70
        self.assertEqual(self.bot.dungeon_floor_now(), 70)
        self.assertTrue(self.bot.deep_mode())
        self.bot.CFG.DEEP_FROM = False
        self.assertFalse(self.bot.deep_mode())

    def test_deep_mode_after_equipment(self):
        # 02.12. [Nutzer]: Standard = sobald die noetige Ausruestung da ist, unabhaengig von der Etage.
        self.assertEqual(self.bot.CFG.DEEP_FROM, 'ausruestung')
        self.set_floor(1, 90)
        self.assertFalse(self.bot.deep_mode())
        self.bot.state.deep_ready = True
        self.set_floor(1, 20)
        self.assertTrue(self.bot.deep_mode())
        self.assertNotIn('kapsel', list(self.bot.CFG.DEEP_NEEDS.values()))

    def test_no_hunt_in_deep_mode(self):
        self.set_floor(70, 2)
        analysis = self.lua.table_from({'path_to': lambda x, y: None})
        self.assertIsNone(self.bot.choose_hunt(self.lua.table_from({}), analysis, None, 15, 15, 71, 'k', 0))

    def test_deep_dodge_settings_apply(self):
        self.b[0x0622 + 9] = 0
        self.b[0x06BA + 9], self.b[0x06E2 + 9] = 17, 15
        self.b[0x0692 + 9], self.b[0x070A + 9] = LEFT, 0x0E
        self.b[0x0692] = RIGHT
        goal = self.lua.table_from({'kind': 'stairs', 'x': 25, 'y': 15})
        self.bot.CFG.DEEP_FROM = 70
        self.set_floor(1, 10)
        self.assertIsNotNone(self.bot.dodge_decide(15, 15, self.right, goal, 25, 15))
        self.bot.state.dodge_at = self.lua.table_from({})
        self.bot.state.dodge_sig = self.lua.table_from({})
        self.bot.state.dodges = 0
        self.set_floor(70, 1)
        self.bot.CFG.DEEP_DODGE.LIMIT = 0               # Tiefenwert greift statt CFG.DODGE_LIMIT
        self.assertIsNone(self.bot.dodge_decide(15, 15, self.right, goal, 25, 15))


if __name__ == '__main__':
    unittest.main()
