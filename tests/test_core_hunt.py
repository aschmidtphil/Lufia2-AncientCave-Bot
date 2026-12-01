"""15.11.: Klotz-/Core-Jagd auf jeder Etage (choose_hunt aus der Startdatei, simuliertes WRAM)."""
import unittest

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class CoreHuntTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.b = bytearray(0x20000)
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, domain: self.b[a]})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        prefix = script.split('local function heal_tile_needed()', 1)[0]
        prefix = prefix.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
        self.only_cores = prefix
        # Bisherige Tests pruefen den alten Raeum-/Stufenmodus (seit 29.11. per Standard aus).
        prefix = prefix.replace('CLEAR_UNTIL_FLOOR = false,', 'CLEAR_UNTIL_FLOOR = 10,')
        prefix = prefix.replace('HUNT_UNTIL_FLOOR = 0,', 'HUNT_UNTIL_FLOOR = 10,')
        prefix = prefix.replace('LEVEL_TARGETS = false,', 'LEVEL_TARGETS = {{floor=1,level=1},{floor=20,level=10},{floor=40,level=18},{floor=43,level=22},{floor=99,level=29}},')
        self.choose, self.state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
            prefix+'\nreturn choose_hunt,state')
        for slot in range(8, 40):
            self.b[0x0622+slot] = 0x04  # inaktiv
        self.groups = {}
        self.x, self.y = 20, 20

    def enemy(self, slot, x, y, ids):
        self.b[0x0622+slot] = 0
        self.b[0x06BA+slot], self.b[0x06E2+slot] = x, y
        self.b[0x0692+slot] = 0
        self.groups[slot] = ids

    def field_encounters(self, r, o):
        return self.lua.table_from([self.lua.table_from({'slot': s, 'ids': self.lua.table_from(ids)})
                                    for s, ids in self.groups.items()])

    def path_to(self, ex, ey):
        if (ex, ey) in getattr(self, 'unreachable', ()):
            return None
        n = abs(ex-self.x)+abs(ey-self.y)
        return self.lua.table_from([self.lua.table_from({'dx': 0, 'dy': 0, 'name': 'x'})]*n)

    def party(self, *fractions):
        return self.lua.table_from({'party_valid': True, 'phase': 'field_candidate', 'party': self.lua.table_from([
            self.lua.table_from({'valid': True, 'hp': int(100*f), 'max_hp': 100, 'status': 0}) for f in fractions])})

    def run_choose(self, floor, o=None, loot=None):
        analysis = self.lua.table_from({'path_to': self.path_to})
        return self.choose(o or self.party(1, 1, 1, 1), analysis, loot, self.x, self.y, floor, 'k', self.field_encounters)

    def test_default_hunts_only_cores_from_floor_1(self):
        # 29.11. [Nutzer]: "wir jagen nur noch Kloetze" - Standardwerte, keine Jagd auf gewoehnliche Gegner.
        choose, _ = self.lua.eval("function(s) return assert(load(s,'main'))() end")(self.only_cores+' return choose_hunt,state')
        self.choose = choose
        self.enemy(9, 21, 20, [18])
        lvl1 = self.lua.table_from({'party_valid': True, 'phase': 'field_candidate', 'party': self.lua.table_from([
            self.lua.table_from({'valid': True, 'hp': 100, 'max_hp': 100, 'status': 0, 'level': 1}) for _ in range(4)])})
        self.assertIsNone(self.run_choose(2, o=lvl1))
        self.assertIsNone(self.run_choose(30, o=lvl1))
        self.enemy(10, 30, 20, [167, 18])
        self.assertEqual(self.run_choose(2, o=lvl1).slot, 10)

    def straight_choose(self):
        src = self.only_cores.replace('HUNT_STRAIGHT = false,', 'HUNT_STRAIGHT = true,')
        src = src.replace('HUNT_UNTIL_FLOOR = 0,', 'HUNT_UNTIL_FLOOR = 10,')
        choose, _ = self.lua.eval("function(s) return assert(load(s,'main'))() end")(src+' return choose_hunt,state')
        self.choose = choose

    def test_straight_approach_ends_with_two_equal_steps(self):
        # 29.11. [DE Testraum]: Blick vor dem letzten Schritt zaehlt -> gerade anlaufen.
        self.straight_choose()
        self.enemy(9, 25, 20, [18])
        c = self.run_choose(5)
        self.assertTrue(c.straight)
        names = [c.path[k].name for k in range(1, len(c.path)+1)]
        self.assertEqual(names[-1], names[-2])

    def test_straight_approach_adjacent_and_facing_is_one_step(self):
        self.straight_choose()
        self.enemy(9, 21, 20, [18])
        self.b[0x0692] = 6  # Maxim blickt nach rechts, Gegner rechts daneben
        self.b[0x0692+9] = 6  # Gegner blickt weg (nach rechts): Maxim steht schon dahinter
        c = self.run_choose(5)
        self.assertEqual([c.path[k].name for k in range(1, len(c.path)+1)], ['Right'])

    def test_late_floor_ignores_normal_enemy_but_hunts_lavaklotz_far_away(self):
        self.enemy(9, 22, 20, [113, 113])
        self.assertIsNone(self.run_choose(32))
        self.enemy(10, 20, 60, [168, 167, 168])  # 40 Schritte, wie Etage 32 im Trace
        c = self.run_choose(32)
        self.assertEqual((c.slot, c.core, c.ids), (10, True, '168/167/168'))

    def test_core_preferred_over_nearer_normal_enemy_in_early_phase(self):
        self.enemy(9, 21, 20, [18])
        self.assertEqual(self.run_choose(5).slot, 9)
        self.enemy(10, 30, 20, [167, 167])
        self.assertEqual(self.run_choose(5).slot, 10)

    def test_core_beats_chest_detour_and_respects_health(self):
        self.enemy(10, 20, 45, [167])
        loot = self.lua.table_from({'route': self.lua.table_from({'steps': 3})})
        self.assertEqual(self.run_choose(40, loot=loot).slot, 10)
        self.assertIsNone(self.run_choose(40, o=self.party(1, 1, 0.25, 1)))
        self.assertEqual(self.run_choose(40, o=self.party(1, 0.6, 0.35, 0.6)).slot, 10)

    def test_clear_mode_hunts_far_normal_enemy_until_floor_10_only(self):
        # 29.11. Versuch "weniger kaempfen": Raeummodus nur noch bis Etage 10 (vorher 20).
        self.enemy(9, 20, 80, [18])  # 60 Schritte > HUNT_MAX_STEPS
        c = self.run_choose(8)
        self.assertEqual((c.slot, c.clear), (9, True))
        self.assertIsNone(self.run_choose(11))

    def test_party_below_level_target_hunts_normal_enemies(self):
        # Stufenziel Etage 30: 10 + 8*10/20 = 14. Stufe 9 liegt darunter -> naher Gegner wird gejagt.
        self.enemy(9, 22, 20, [113, 113])
        def party(level):
            return self.lua.table_from({'party_valid': True, 'phase': 'field_candidate', 'party': self.lua.table_from([
                self.lua.table_from({'valid': True, 'hp': 100, 'max_hp': 100, 'status': 0, 'level': level})
                for _ in range(4)])})
        self.assertIsNotNone(self.run_choose(30, o=party(9)))
        self.assertIsNone(self.run_choose(30, o=party(15)))

    def test_clear_mode_ignores_party_health_but_takes_nearer_chest_first(self):
        # 22.11. Nutzer: bis Etage 20 keine Jagdschwelle - alle Gegner bekaempfen.
        self.enemy(9, 20, 40, [18])
        self.assertIsNotNone(self.run_choose(10, o=self.party(1, 1, 0.4, 1)))
        loot = self.lua.table_from({'route': self.lua.table_from({'steps': 5})})
        self.assertIsNone(self.run_choose(10, loot=loot))  # Truhe zuerst, Gegner danach

    def test_core_on_unreachable_wall_tile_is_hunted_via_neighbour(self):
        # 19.11. run_20261119_123156, Etage 11: Lavaklotz floh auf Wandkachel 20 bei (7,52).
        self.unreachable = {(10, 20)}
        self.enemy(10, 10, 20, [167, 167, 167, 167])
        c = self.run_choose(11)
        self.assertEqual((c.slot, c.core, c.adjacent), (10, True, True))
        self.assertEqual(len(c.path), 10)  # 9 Schritte zum Nachbarfeld (11,20) + 1 in den Klotz
        self.assertEqual(c.path[len(c.path)].name, 'Left')
        self.x = 11  # schon daneben: direkt hinein
        c = self.run_choose(11)
        self.assertEqual((len(c.path), c.path[1].name), (1, 'Left'))

    def test_reachable_core_keeps_normal_path(self):
        self.enemy(10, 10, 20, [167])
        c = self.run_choose(11)
        self.assertIsNone(c.adjacent)
        self.assertTrue(c.behind)  # unchanged: approach from behind (+2 steps)

    def test_hunt_path_never_ends_on_the_stairs(self):
        # 27.11. Nutzer: beim Jagen auf die Treppe gelaufen, Truhen und Gegner verpasst.
        def straight(ex, ey):
            n = ex-self.x
            return self.lua.table_from([self.lua.table_from({'dx': 1, 'dy': 0, 'name': 'Right'})]*n)
        self.path_to = straight
        self.enemy(9, 25, 20, [18])
        self.b[0x1E6AB], self.b[0x1E6AC] = 25, 20      # Gegner steht auf der Treppe
        self.assertIsNone(self.run_choose(5))
        self.b[0x1E6AB], self.b[0x1E6AC] = 23, 20      # Treppe auf dem Weg
        self.assertIsNone(self.run_choose(5))
        self.b[0x1E6AB], self.b[0x1E6AC] = 23, 25      # Treppe abseits
        self.assertEqual(self.run_choose(5).slot, 9)

    def run_with_loot(self, floor, chest_xy, steps):
        loot = self.lua.table_from({'route': self.lua.table_from({'steps': steps, 'x': chest_xy[0], 'y': chest_xy[1]})})
        analysis = self.lua.table_from({'path_to': self.path_to,
                                        'steps_between': lambda fx, fy, tx, ty: abs(fx-tx)+abs(fy-ty)})
        return self.choose(self.party(1, 1, 1, 1), analysis, loot, self.x, self.y, floor, 'k', self.field_encounters)

    def test_clear_mode_hunts_only_enemies_on_the_way_to_the_chest(self):
        # 28.11. Nutzer: unterwegs kaempfen statt quer ueber die Karte jagen.
        self.enemy(9, 30, 20, [18])      # in Richtung der Truhe (40,20): 10 + 10 - 20 = 0 Umweg
        self.enemy(10, 20, 26, [18])     # 6 Schritte, aber abseits: 6 + 26 - 20 = 12 Umweg
        c = self.run_with_loot(10, (40, 20), 20)
        self.assertEqual(c.slot, 9)
        self.assertEqual(c.extra, 0)
        self.groups.pop(9); self.b[0x0622+9] = 0x04
        self.assertIsNone(self.run_with_loot(10, (40, 20), 20))   # abseits -> erst die Truhe

    def test_hunt_target_is_kept_unless_another_is_clearly_nearer(self):
        self.enemy(9, 30, 20, [18])
        self.assertEqual(self.run_choose(10).slot, 9)    # 10 Schritte
        self.enemy(10, 12, 20, [18])                     # 8 Schritte: nicht deutlich naeher
        self.assertEqual(self.run_choose(10).slot, 9)
        self.enemy(10, 15, 20, [18])                     # 5 Schritte: deutlich naeher
        self.assertEqual(self.run_choose(10).slot, 10)

    def test_disabled_core_hunt_and_too_far_core(self):
        self.enemy(10, 20, 120, [167])  # 100 Schritte > HUNT_CORE_MAX_STEPS
        self.assertIsNone(self.run_choose(32))


if __name__ == '__main__':
    unittest.main()


@unittest.skipUnless(LuaRuntime, 'lupa required')
class StalkPlanTests(unittest.TestCase):
    """29.11. [Nutzer, DE-Aufnahme 220224]: Lauern gegen Muster 0B (0-0-1), Hydra 2 breit."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.b = bytearray(0x20000)
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, domain: self.b[a]})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        prefix = script.split('local function heal_tile_needed()', 1)[0]
        prefix = prefix.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
        self.plan, self.state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
            prefix+' return stalk_plan,state')
        for slot in range(8, 40):
            self.b[0x0622+slot] = 0x04
        self.slot = 9
        self.b[0x0622+9] = 0
        self.b[0x06BA+9], self.b[0x06E2+9] = 24, 20
        self.b[0x070A+9] = 0x0B
        self.b[0x1E216+9] = 0x03
        self.b[0x0692+9] = 0  # blickt nach unten -> Ruecken oben
        self.b[0x0692] = 0

    def run_plan(self, x, y, since=0, seen=True):
        self.state.phase = self.lua.eval('function(s,n) return {snap={},since={[9]=s},seen={[9]=n},act=0} end')(since, seen)
        def path_to(ex, ey):
            n = abs(ex-x)+abs(ey-y)
            return self.lua.table_from([self.lua.table_from({'dx': 0, 'dy': 0, 'name': 'x'})]*n)
        analysis = self.lua.table_from({'path_to': path_to})
        res = self.plan(analysis, x, y, self.slot)
        mode, path = res if isinstance(res, tuple) else (res, None)
        names = [path[k].name for k in range(1, len(path)+1)] if path else []
        return mode, names

    def test_just_moved_and_three_behind_goes_straight_in(self):
        mode, names = self.run_plan(24, 17, since=0)
        self.assertEqual(mode, 'go')
        self.assertEqual(names, ['Down', 'Down', 'Down'])

    def test_right_half_of_wide_hydra_counts(self):
        mode, names = self.run_plan(25, 18, since=0)
        self.assertEqual((mode, names), ('go', ['Down', 'Down']))

    def test_no_go_when_it_moves_before_contact(self):
        # since=1: nur noch 2 Aktionen -> von 3 dahinter zu weit, warten.
        self.assertEqual(self.run_plan(24, 17, since=1)[0], 'swing')

    def test_distance_three_at_its_side_circles_toward_back(self):
        # Seitlich auf Abstand 3: Richtung Feld 3 hinter dem Ruecken (24,17), Abstand bleibt >= 3.
        self.assertEqual(self.run_plan(21, 20, since=0)[0], 'move')
        self.assertEqual(self.run_plan(21, 20, since=2)[0], 'swing')  # vor ihrem Zug: schlagen

    def test_on_waiting_spot_behind_swings(self):
        self.assertEqual(self.run_plan(24, 17, since=2)[0], 'swing')

    def test_distance_two_before_its_move_steps_back(self):
        mode, names = self.run_plan(22, 20, since=2)
        self.assertEqual((mode, len(names)), ('move', 1))

    def test_distance_two_after_its_move_circles(self):
        self.assertEqual(self.run_plan(22, 20, since=0)[0], 'move')

    def test_unknown_phase_keeps_three(self):
        self.assertEqual(self.run_plan(24, 17, seen=False)[0], 'swing')

    def test_adjacent_gives_up(self):
        self.assertIsNone(self.run_plan(23, 20, since=0)[0])

    def test_far_away_approaches_one_step(self):
        self.assertEqual(self.run_plan(24, 13, since=2)[0], 'move')

    def test_other_enemy_close_makes_maxim_step_away(self):
        # 30.11. [DE Testraum F3]: nicht abbrechen, sondern auf ein sicheres Feld ausweichen.
        self.b[0x0622+12] = 0
        self.b[0x06BA+12], self.b[0x06E2+12] = 24, 15
        self.assertEqual(self.run_plan(24, 13, since=2)[0], 'move')
        self.assertEqual(self.state.stalk_wait, 'ausweichen_anderer_gegner')

    def test_stalk_never_steps_onto_stairs(self):
        # 30.11. [Nutzer]: Treppe beim Lauern gesperrt. Echte Wege: erst senkrecht, dann waagerecht.
        self.b[0x1E6AB], self.b[0x1E6AC] = 24, 14  # Treppe direkt unter Maxim
        x, y = 24, 13
        self.state.phase = self.lua.eval('function() return {snap={},since={[9]=2},seen={[9]=true},act=0} end')()
        def step(dx, dy, name):
            return self.lua.table_from({'dx': dx, 'dy': dy, 'name': name})
        def path_to(ex, ey):
            out = []
            sy = 1 if ey > y else -1
            out += [step(0, sy, 'Down' if sy > 0 else 'Up')]*abs(ey-y)
            sx = 1 if ex > x else -1
            out += [step(sx, 0, 'Right' if sx > 0 else 'Left')]*abs(ex-x)
            return self.lua.table_from(out)
        res = self.plan(self.lua.table_from({'path_to': path_to}), x, y, 9)
        mode, path = res if isinstance(res, tuple) else (res, None)
        if path:
            self.assertNotEqual(path[1].name, 'Down')

    def test_waits_on_axis_whose_far_side_is_blocked(self):
        # 29.11. [Nutzer]: nur ein blockierter Schritt weg von uns haelt den Abstand bei 3.
        # Wand rechts neben der 2 breiten Hydra (Anker 24,20 -> Felder 24/25): Wartefeld 3 links = (21,20).
        self.b[0x4000+20*96+26] = 0x02  # nicht begehbar (Truhe)
        self.run_plan(21, 14, since=1)
        self.assertEqual(self.state.stalk_wait, '0,6,sperre_Right')



@unittest.skipUnless(LuaRuntime, 'lupa required')
class RngPredictTests(unittest.TestCase):
    """30.11. [US-Decomp system/random.c, DE Testraum]: Zufallstabelle vorhersagen, Hydra-Richtung planen."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.b = bytearray(0x20000)
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, domain: self.b[a]})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        prefix = script.split('local function heal_tile_needed()', 1)[0]
        prefix = prefix.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,')
        self.peek, self.read, self.plan, self.state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
            prefix+' return rng_peek,rng_read,stalk_plan,state')
        for slot in range(8, 40):
            self.b[0x0622+slot] = 0x04

    def test_peek_matches_game_refill(self):
        for k in range(55):
            self.b[0x0521+k] = (k*37+11) % 256
        self.b[0x0559] = 0x35
        t, idx = self.read()
        tab = [(k*37+11) % 256 for k in range(55)]
        def refill(c):
            for i in range(24):
                c[i] ^= c[i+31]
            for i in range(24, 55):
                c[i] ^= c[i-24]
        c = tab[:]
        i = 0x35
        expect = []
        for _ in range(5):
            i += 1
            if i >= 0x37:
                refill(c)
                i = 0
            expect.append(c[i])
        self.assertEqual([self.peek(t, idx, n) for n in range(1, 6)], expect)

    def test_predicted_move_right_goes_three_behind_new_spot(self):
        self.b[0x0622+9] = 0
        self.b[0x06BA+9], self.b[0x06E2+9] = 24, 20
        self.b[0x070A+9], self.b[0x1E216+9], self.b[0x0692+9] = 0x0B, 0x03, 0
        self.b[0x0559] = 5
        self.b[0x0521+7] = 0xF0  # Zufall(4)=3 -> rechts, Versatz 2
        self.state.phase = self.lua.eval('function() return {snap={},since={[9]=2},seen={[9]=true},act=0} end')()
        x, y = 22, 19
        def path_to(ex, ey):
            n = abs(ex-x)+abs(ey-y)
            return self.lua.table_from([self.lua.table_from({'dx': 0, 'dy': 1, 'name': 'Down'})]*n)
        res = self.plan(self.lua.table_from({'path_to': path_to}), x, y, 9)
        self.assertEqual(res[0], 'move')
        self.assertIn('vorhersage_Right', self.state.stalk_wait)

    def test_no_path_to_start_tile_does_not_crash(self):
        # 30.11. [DE Testraum F3]: kein Weg zum Anlauffeld (q=nil) liess stalk_plan abstuerzen.
        self.state.phase = self.lua.eval('function() return {snap={},since={[9]=0},seen={[9]=true},act=0} end')()
        def path_to(ex, ey):
            return None
        res = self.plan(self.lua.table_from({'path_to': path_to}), 24, 16, 9)
        mode = res[0] if isinstance(res, tuple) else res
        self.assertIn(mode, (None, 'swing', 'move', 'go'))

