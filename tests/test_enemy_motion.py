"""02.12.2026: Bewegungsvorhersage je Muster (lufia_enemy_motion.lua) und Ausweichen/Anlaufen im Bot (CFG.DODGE)."""
import importlib.util
import os
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime

spec = importlib.util.spec_from_file_location('replay_floor_route', ROOT / 'Python Skripte' / 'replay_floor_route.py')
replay = importlib.util.module_from_spec(spec)
if LuaRuntime:
    spec.loader.exec_module(replay)

DOWN, LEFT, UP, RIGHT = 0, 2, 4, 6


@unittest.skipUnless(LuaRuntime, 'lupa required')
class MotionModelTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.execute((LUA/'lufia_enemy_motion.lua').read_text(encoding='utf-8'))
        self.t = self.lua.table_from
        self.free = self.lua.eval('function() return true end')

    def outcomes(self, pattern, x, y, face, px, py, step=None, timer=None, active=None, passf=None):
        e = self.t({'x': x, 'y': y, 'face': face, 'pattern': pattern, 'timer': timer, 'active': active})
        ctx = self.t({'px': px, 'py': py, 'step': step, 'pass': passf or self.free})
        res = {}
        for o in self.m.step(e, ctx).values():
            res[(o.x, o.y)] = res.get((o.x, o.y), 0) + o.p
        self.assertAlmostEqual(sum(res.values()), 1.0, places=6)
        return res

    # Blicktabelle [US-Decomp, DE-ROM bytegleich]
    def test_contact_classes(self):
        cc = lambda pf, px, py, ef, ex, ey: self.m.contact_class(pf, px, py, ef, ex, ey)[0]
        self.assertEqual(cc(RIGHT, 10, 10, RIGHT, 11, 10), '7F')    # wir blicken hin, er weg: sicherer Erstschlag
        self.assertEqual(cc(RIGHT, 10, 10, UP, 11, 10), '3F')       # er seitlich
        self.assertEqual(cc(UP, 10, 10, RIGHT, 11, 10), '3F')       # wir seitlich, er weg
        self.assertEqual(cc(RIGHT, 10, 10, LEFT, 11, 10), 'normal') # Auge in Auge
        self.assertEqual(cc(UP, 10, 10, LEFT, 11, 10), 'BF')        # wir seitlich, er zugewandt
        self.assertEqual(cc(LEFT, 10, 10, LEFT, 11, 10), '80')      # Ruecken zu ihm, er zugewandt
        self.assertEqual(cc(LEFT, 10, 10, RIGHT, 11, 10), 'normal') # beide abgewandt
        self.assertEqual(cc(RIGHT, 11, 10, RIGHT, 11, 10), '7F')    # gleiches Feld: als stuenden wir links daneben

    def test_relative_movers_follow_our_step(self):
        # 1E im Uhrzeigersinn zu unserem Schritt (DE 100 %): wir gehen hoch -> er geht nach rechts
        r = self.outcomes(0x1E, 20, 20, DOWN, 15, 15, step=UP)
        self.assertGreater(r[(21, 20)], 0.6)
        self.assertNotIn((20, 19), r)
        # 0D entgegengesetzt: wir gehen nach rechts -> er nach links
        r = self.outcomes(0x0D, 20, 20, DOWN, 15, 15, step=RIGHT)
        self.assertGreater(r[(19, 20)], 0.5)
        # Schlag/Warten: Relativlaeufer bleiben stehen
        self.assertEqual(self.outcomes(0x1E, 20, 20, DOWN, 15, 15, step=None), {(20, 20): 1.0})

    def test_proximity_is_chebyshev_to_new_tile(self):
        # Muster 13: bis 3 (groessere Achse) auf uns zu, ab 4 nichts
        near = self.outcomes(0x13, 20, 20, DOWN, 23, 22)
        self.assertGreater(near.get((21, 20), 0) + near.get((20, 21), 0), 0.8)
        far = self.outcomes(0x13, 20, 20, DOWN, 24, 21)
        self.assertEqual(far, {(20, 20): 1.0})

    def test_toward_prefers_larger_axis(self):
        r = self.outcomes(0x13, 20, 20, DOWN, 23, 21)
        self.assertGreater(r[(21, 20)], r[(20, 21)])

    def test_sequence_timer(self):
        moves = lambda t: 1 - self.outcomes(0x0B, 20, 20, DOWN, 26, 24, timer=t).get((20, 20), 0)
        self.assertGreater(moves(1), 0.85)   # 1 = zieht mit unserer naechsten Aktion
        self.assertLess(moves(0), 0.1)
        self.assertLess(moves(2), 0.1)
        self.assertEqual([self.m.next_timer(0x0B, t) for t in (1, 0, 2)], [0, 2, 1])
        self.assertIsNone(self.m.next_timer(0x13, 1))

    def test_wall_walker_turns_counterclockwise_first(self):
        # 31: erstes freies Feld von (Blick) gegen den Uhrzeigersinn, vorwaerts, im Uhrzeigersinn, hinten.
        # Blick unten, gegen den Uhrzeigersinn = rechts
        r = self.outcomes(0x31, 20, 20, DOWN, 26, 24)
        self.assertGreater(r[(21, 20)], 0.8)
        blocked_right = self.lua.eval('function(x,y,nx,ny) return nx<=x end')
        r = self.outcomes(0x31, 20, 20, DOWN, 26, 24, passf=blocked_right)
        self.assertGreater(r[(20, 21)], 0.8)  # dann vorwaerts (unten)

    def test_static_mimic_never_moves(self):
        self.assertEqual(self.outcomes(0x0E, 20, 20, DOWN, 21, 20), {(20, 20): 1.0})

    def plan(self, enemies, x=10, y=10, face=RIGHT, goal=(20, 10), want=False, can=None):
        gx, gy = goal
        opts = self.t({'x': x, 'y': y, 'face': face, 'H': 3,
                       'enemies': self.t([self.t(e) for e in enemies]),
                       'can': can or self.lua.eval('function(x,y,nx,ny) return ny>=5 and ny<=15 and nx>=5 and nx<=25 end'),
                       'epass': self.lua.eval('function() return true end'),
                       'dist': self.lua.eval('function(gx,gy) return function(x,y) return math.abs(x-gx)+math.abs(y-gy) end end')(gx, gy),
                       'want': self.lua.eval('function(e) return e.want end'),
                       'cost': 1.0, 'bad_w': 2.0, 'want_cost': -1.5, 'progress_w': 0.15, 'wait_cost': 0.05})
        best, by = self.m.plan(opts)
        return best, dict(by.items())

    def test_sidestep_static_blocker(self):
        # starrer Gegner zwei Felder voraus: geradeaus endet neben ihm -> Kontakt; seitlich vorbei
        best, by = self.plan([{'slot': 9, 'x': 12, 'y': 10, 'face': LEFT, 'pattern': 0x0E}])
        self.assertGreater(by['Right'].contact, 0.9)
        self.assertIn(best.name, ('Up', 'Down'))
        self.assertLess(best.contact, 0.05)

    def test_no_detour_without_enemy(self):
        best, _ = self.plan([])
        self.assertEqual(best.name, 'Right')

    def test_hunt_target_from_behind(self):
        # Jagdziel blickt weg (nach rechts), steht 2 Felder voraus: geradeaus hinein = 7F -> gewuenscht
        best, by = self.plan([{'slot': 9, 'x': 12, 'y': 10, 'face': RIGHT, 'pattern': 0x0E, 'want': True}])
        self.assertEqual(best.name, 'Right')
        self.assertLess(by['Right'].score, -1.0)

    def test_avoid_being_hit_from_behind(self):
        # Muster 13 zwei Felder hinter uns (wir blicken weg): bleiben = Ueberraschung droht; weglaufen ist besser
        best, by = self.plan([{'slot': 9, 'x': 8, 'y': 10, 'face': RIGHT, 'pattern': 0x13}])
        self.assertLess(by['Right'].contact, by['wait'].contact)
        self.assertEqual(best.name, 'Right')


def room_map():
    """Raum x=10..29, y=10..19 Boden 00, sonst Wand 30 (altes Wandmodell, wie test_top_edge_route)."""
    b = bytearray(131072)
    for i in range(96 * 84):
        b[0x4000 + i] = 0x30
    for y in range(10, 20):
        for x in range(10, 30):
            b[0x4000 + y * 96 + x] = 0x00
    for i in range(8, 40):
        b[0x0622 + i] = 0xFF
    b[0x6BA], b[0x6E2] = 15, 15
    b[0x1E6A9], b[0x1E6AA] = 15, 15
    b[0x1E6AB], b[0x1E6AC] = 25, 15
    b[0x6A] = 0x83
    return b


EXPORT = """
if __ROUTE_REPLAY then
    return {dodge_decide=dodge_decide,goal_field=goal_field,field_open=field_open,scan_doors=scan_doors,
        scan_bounds=scan_bounds,state=state,CFG=CFG,DIRS=DIRS}
end
"""


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BotDodgeTests(unittest.TestCase):
    def setUp(self):
        self.b = room_map()
        lua = LuaRuntime(unpack_returned_tuples=True)
        g = lua.globals()
        b = self.b
        g.memory = lua.table_from({'read_u8': lambda a, d: b[a]})
        g.joypad = lua.table_from({'set': lambda p, n: None})
        g.emu = lua.table_from({'framecount': lambda: 0, 'frameadvance': lambda: None})
        self.logs = []
        g.console = lua.table_from({'log': lambda s: self.logs.append(str(s))})
        g['__ROUTE_REPLAY'] = True  # g.__X wuerde im Klassenrumpf umbenannt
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
        self.goal = lua.table_from({'kind': 'stairs', 'x': 25, 'y': 15})

    def enemy(self, slot, x, y, face, pattern):
        self.b[0x0622 + slot] = 0
        self.b[0x06BA + slot], self.b[0x06E2 + slot] = x, y
        self.b[0x0692 + slot] = face
        self.b[0x070A + slot] = pattern
        self.b[0x05FA + slot] = 0

    def decide(self):
        self.b[0x0692] = RIGHT
        return self.bot.dodge_decide(15, 15, self.right, self.goal, 25, 15)

    def test_module_loaded_and_field(self):
        self.assertIsNotNone(self.bot.state.motion)
        field = self.bot.goal_field(25, 15)
        self.assertEqual(field[15 * 96 + 15], 10)

    def test_field_to_chest_counts_from_its_neighbours(self):
        self.b[0x4000 + 12 * 96 + 25] = 0x02          # Truhe (nicht begehbar)
        field = self.bot.goal_field(25, 12)
        self.assertEqual(field[15 * 96 + 15], 13)     # 12 Schritte zum Nachbarfeld + 1

    def test_no_enemy_no_dodge(self):
        self.assertIsNone(self.decide())

    def test_sidestep_static_enemy_ahead(self):
        self.enemy(9, 17, 15, LEFT, 0x0E)
        alt = self.decide()
        self.assertIn(alt, ('Up', 'Down'))

    def test_far_enemy_ignored(self):
        self.enemy(9, 25, 19, LEFT, 0x0E)
        self.assertIsNone(self.decide())

    def test_switch_off(self):
        self.enemy(9, 17, 15, LEFT, 0x0E)
        self.bot.CFG.DODGE = False
        self.assertIsNone(self.decide())

    def test_per_tile_limit(self):
        got = []
        for i in range(6):                            # Gegner bewegt sich jedes Mal (neue Lage)
            self.enemy(9, 17, 15, (LEFT, UP)[i % 2], 0x0E)
            got.append(self.decide())
        self.assertEqual(sum(1 for g in got if g), self.bot.CFG.DODGE_PER_TILE)

    def test_no_progress_budget(self):
        # [DE Session 180637 E3]: Wandlaeufer im Gang - Ausweichen an zwei Feldern im Wechsel ohne Fortschritt.
        up = [d for d in self.bot.DIRS.values() if d.name == 'Up'][0]
        got = []
        for i in range(6):
            self.enemy(9, 17, 15, (LEFT, UP, DOWN)[i % 3], 0x0E)
            self.b[0x0692] = RIGHT
            if i % 2 == 0:
                got.append(self.bot.dodge_decide(15, 15, self.right, self.goal, 25, 15))
            else:
                got.append(self.bot.dodge_decide(16, 16, up, self.goal, 25, 15))
        self.assertLessEqual(sum(1 for g in got if g), self.bot.CFG.DODGE_NO_PROGRESS)

    def test_pause_after_loop_signal(self):
        self.enemy(9, 17, 15, LEFT, 0x0E)
        self.bot.state.dodge_pause_until = self.bot.state.actions + 5
        self.assertIsNone(self.decide())

    def test_same_situation_no_second_dodge(self):
        # [DE Session 180637]: reglosem Gegner wiederholt ausgewichen -> Pendeln, Schleifenschutz.
        self.enemy(9, 17, 15, LEFT, 0x0F)
        first = self.decide()
        self.assertIsNotNone(first)
        self.assertIsNone(self.decide())


if __name__ == '__main__':
    unittest.main()
