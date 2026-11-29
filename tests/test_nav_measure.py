"""28.11.: Navigationsmessung (Schritt 1, nur messen) - Tour ueber geoeffnete Truhen und nav_floor."""
import unittest

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class NavMeasureTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        body = script.split('local function nav_state()', 1)[1].split('local function prof_report(reason)', 1)[0]
        self.events = []
        g = self.lua.globals()
        g.EMIT = lambda k, d: self.events.append((k, d))
        prelude = """
local state={floor=3,battles=10}
local DIRS={{dx=0,dy=-1},{dx=1,dy=0},{dx=0,dy=1},{dx=-1,dy=0}}
local function record_event(k,d) EMIT(k,d) end
local function log() end
local function nav_state()"""
        self.api = self.lua.execute(prelude + body + "\nreturn {state=state,nav_state=nav_state,nav_plan=nav_plan,"
                                    "nav_tour=nav_tour,nav_report=nav_report}")

    def analysis(self):
        # Offene Flaeche: Wegstrecke = Manhattan-Abstand
        def steps(fx, fy, tx, ty):
            return abs(fx-tx)+abs(fy-ty)

        def path_to(x, y):
            return self.lua.table_from([0]*(abs(x-0)+abs(y-0)))
        return self.lua.table_from({'steps_between': steps, 'path_to': path_to})

    def test_tour_visits_opened_chests_in_good_order_and_ends_at_stairs(self):
        t = self.lua.table_from
        # Start (0,0); Truhen bei x=10 und x=2 auf einer Linie; Treppe (12,0)
        chests = t([t({'index': 0, 'x': 10, 'y': 1, 'valid': True, 'open': False}),
                    t({'index': 1, 'x': 2, 'y': 1, 'valid': True, 'open': False}),
                    t({'index': 2, 'x': 6, 'y': 9, 'valid': True, 'open': False})])
        o = t({'x': 0, 'y': 0, 'sx': 12, 'sy': 0, 'chests': chests})
        api = self.api
        api.nav_plan(o, self.analysis())
        n = api.nav_state()
        n.opened[0] = True
        n.opened[1] = True
        n.total = 40
        n.steps.chest = 30
        n.steps.stairs = 10
        n.loot_switch = 3
        api.state.battles = 14
        api.nav_report('floor')
        kind, d = self.events[-1]
        self.assertEqual(kind, 'nav_floor')
        self.assertIn('steps=40;chest=30;stairs=10;loot_switch=3', d)
        self.assertIn('battles=4;chests=2/3;left=1', d)
        # Nachbarfelder (Weg ab Start am kuerzesten): (1,1)? -> Truhe 1 via (2,0), Truhe 0 via (10,0)
        self.assertIn('tour=12;direct=12', d)

    def test_tour_without_stairs_on_death(self):
        t = self.lua.table_from
        chests = t([t({'index': 0, 'x': 5, 'y': 1, 'valid': True, 'open': False})])
        o = t({'x': 0, 'y': 0, 'sx': 20, 'sy': 0, 'chests': chests})
        api = self.api
        api.nav_plan(o, self.analysis())
        api.nav_state().opened[0] = True
        api.nav_report('end')
        self.assertIn('tour=5;', self.events[-1][1])


if __name__ == '__main__':
    unittest.main()
