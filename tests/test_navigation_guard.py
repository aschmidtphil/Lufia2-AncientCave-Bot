"""Repeated movement cycles, bounded recovery and the recorded floor-4 corridor."""
from contextlib import chdir
import csv
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class NavigationGuardTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.module = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_navigation_guard.lua').read_text(encoding='utf-8'))
        self.guard = self.module.new()
        self.goal = self.lua.table_from({'kind': 'stairs', 'x': 20, 'y': 0})
        self.right = self.lua.table_from({'name': 'Right', 'dx': 1, 'dy': 0})
        self.path = self.lua.table_from([self.right]*12)

    def plan(self, x, y=0, context='floor', valid=True, safe=True):
        return self.guard.plan(x, y, context, self.goal, self.path,
                               lambda g: valid, lambda *a: safe)

    def trigger(self):
        for x in [29, 28, 27, 28]*3:
            goal, path, signal = self.plan(x, 28)
            if signal and signal.kind == 'recovery':
                return goal, path, signal
        self.fail('three repeated corridor cycles went undetected')

    def test_detects_three_cell_cycle_and_follows_bounded_segment(self):
        goal, path, signal = self.trigger()
        self.assertEqual(signal.period, 4)
        self.assertEqual(len(path), 8)
        x, y = self.guard.x, self.guard.y
        for _ in range(8):
            x += 1
            _, path, _ = self.plan(x, y)
        self.assertIsNone(self.guard.lock)
        self.assertGreater(x, 29)

    def test_does_not_flag_standing_still_or_ordinary_walk(self):
        for x in [1]*30+list(range(1, 31)):
            self.assertIsNone(self.plan(x)[2])
        self.assertEqual(self.guard.recoveries, 0)

    def test_fresh_hazard_or_invalid_target_cancels_committed_route(self):
        for mode in ['hazard', 'target']:
            with self.subTest(mode=mode):
                self.setUp()
                self.trigger()
                _, _, signal = self.plan(self.guard.x, self.guard.y,
                                         valid=mode != 'target', safe=mode != 'hazard')
                self.assertEqual(signal.kind, 'cancelled')
                self.assertIsNone(self.guard.lock)

    def test_context_change_and_manual_displacement_discard_cached_steps(self):
        for mode in ['context', 'position']:
            with self.subTest(mode=mode):
                self.setUp()
                self.trigger()
                x, y = self.guard.x, self.guard.y
                self.plan(x+10 if mode == 'position' else x, y,
                          context='new floor' if mode == 'context' else 'floor')
                self.assertIsNone(self.guard.lock)
                self.assertEqual(self.guard.recoveries, 0)

    def test_persistent_cycles_exhaust_recovery_budget(self):
        self.guard = self.module.new(self.lua.table_from({'max_recoveries': 2}))
        for i in range(100):
            _, _, signal = self.plan([29, 28, 27, 28][i % 4], 28)
            # Simulate an unresponsive path follower: no cached segment succeeds.
            self.guard.lock = None
            if signal and signal.kind == 'exhausted':
                self.assertEqual(signal.recoveries, 3)
                return
        self.fail('movement cycle was allowed to run indefinitely')

    def recorded_scene(self, edge_walls=False):
        lab = ROOT/'Lufia_RAM_Lab'
        csv_path = lab/'run_20261111_094237_events.csv'
        grid = lab/'run_20261111_094237_floor_04_field_grid.bin'
        if not csv_path.exists() or not grid.exists():
            self.skipTest('private recorded floor-4 scene unavailable')
        rows = list(csv.DictReader(csv_path.read_text(encoding='utf-8-sig').splitlines()))
        moves = [r for r in rows if r.get('floor') == '4' and r.get('kind') == 'move']
        start = next(i for i, r in enumerate(moves) if (r['x'], r['y']) == ('27', '28'))
        cycle = moves[start:start+4]
        self.assertEqual([(int(r['x']), int(r['y'])) for r in cycle],
                         [(27, 28), (28, 28), (29, 28), (28, 28)])
        b = synthetic()
        b[0x4000:0x6000] = grid.read_bytes()
        b[0x1E6A0:0x1E7A0] = (lab/'run_20261111_094237_floor_04_cave_header.bin').read_bytes()
        b[0x5F0:0x7F0] = (lab/'run_20261111_094237_floor_04_actors.bin').read_bytes()
        put16(b, 0xBBE, 60)
        b[0x1E696], b[0x1E733] = 5, 2  # fourth floor, chest 1 already open
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: b[a]})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        # 19.11.: die Aufnahme stammt aus dem alten Wandmodell; neues Modell nur auf Wunsch.
        assert 'EDGE_WALLS = true,' in script
        if not edge_walls:
            script = script.replace('EDGE_WALLS = true,', 'EDGE_WALLS = false,')
        # 29.11.: Aufnahme (Etage 4) prueft den Weg zur Truhe; die neue Etage-1-4-Truhensperre aus.
        assert 'CHEST_SKIP_UNTIL_FLOOR = 4,' in script
        script = script.replace('CHEST_SKIP_UNTIL_FLOOR = 4,', 'CHEST_SKIP_UNTIL_FLOOR = false,')
        prefix = script.split('state.stair_retries=0', 1)[0]
        with chdir(LUA):
            api = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
                prefix+'\nscan_doors();scan_bounds();return {state=state,edge=loot_edge,'
                'safe=recovery_step_allowed,core=monitor_module.core,loot=loot_module,values=loot_values}')
        mem = self.lua.table_from({'points': 0})
        def observe_at(x, y, enemies):
            b[0x6BA], b[0x6E2] = x, y
            b[0x4000+y*96+x] = 1
            for slot in range(8, 40):
                b[0x622+slot] = 4
            for entry in enemies.split(';'):
                slot, ex, ey = map(int, entry.split(':'))
                b[0x622+slot] = 0
                b[0x6BA+slot], b[0x6E2+slot] = ex, ey
            o = api.core.decode(lambda a: b[a])
            es = self.lua.table_from([self.lua.table_from({'x': int(e.split(':')[1]),
                                                          'y': int(e.split(':')[2])})
                                       for e in enemies.split(';')])
            a = api.core.analyze_routes(o, api.edge, es,
                                        self.lua.table_from({'enemy_cost': 12, 'near_cost': 1}))
            # Keep the actual recorded sticky chest target, with normal policy checks.
            mem.floor = str(o.floor_raw)+':'+o.signature
            mem.failed = mem.failed or self.lua.table()
            mem.credited = mem.credited or self.lua.table()
            mem.target, mem.moves = 2, 0
            selected, ranks = api.loot.choose(o, a, mem, api['values'])
            self.assertIsNotNone(selected)
            self.assertEqual(selected.chest.index, 2)
            return selected, ranks
        return cycle, observe_at, api

    def test_recorded_enemy_cycle_reproduces_replanning_oscillation(self):
        cycle, observe_at, _ = self.recorded_scene()
        for i, row in enumerate(cycle):
            x, y = int(row['x']), int(row['y'])
            selected, _ = observe_at(x, y, row['enemies'])
            step = selected.route.path[1]
            expected = cycle[(i+1) % 4]
            self.assertEqual((x+step.dx, y+step.dy), (int(expected['x']), int(expected['y'])))

    def test_edge_wall_model_reaches_recorded_chest_without_oscillation(self):
        # 19.11.: mit Kantenwaenden kein Pendeln zwischen (27..29,28): Truhe direkt erreicht.
        cycle, observe_at, api = self.recorded_scene(edge_walls=True)
        x, y = 27, 28
        visited = []
        for i in range(40):
            selected, _ = observe_at(x, y, cycle[i % 4]['enemies'])
            c = selected.chest
            if len(selected.route.path) == 0:
                self.assertEqual(abs(x-c.x)+abs(y-c.y), 1)
                self.assertLessEqual(visited.count((28, 28)), 1)
                return
            step = selected.route.path[1]
            self.assertTrue(api.edge(x, y, x+step.dx, y+step.dy, step))
            x, y = x+step.dx, y+step.dy
            visited.append((x, y))
        self.fail('chest not reached with edge walls')

    def test_recovery_leaves_recorded_corridor_with_live_policy_and_edges(self):
        cycle, observe_at, api = self.recorded_scene()
        x, y = 27, 28
        recovery_at = None
        left_corridor = False
        for i in range(100):
            selected, ranks = observe_at(x, y, cycle[i % 4]['enemies'])
            c = selected.chest
            if len(selected.route.path) == 0:
                self.assertTrue(left_corridor)
                self.assertEqual(abs(x-c.x)+abs(y-c.y), 1)
                return
            goal = self.lua.table_from({'kind': 'chest', 'index': 2, 'x': c.x, 'y': c.y, 'raw': c.raw})
            actual_goal, path, signal = self.guard.plan(x, y, 'recorded-floor-4', goal, selected.route.path,
                                                       lambda g: ranks[g.index] is not None, api.safe)
            if signal:
                self.assertNotEqual(signal.kind, 'exhausted')
                if signal.kind == 'recovery':
                    recovery_at = i
            self.assertEqual(actual_goal.index, 2)
            step = path[1]
            self.assertTrue(api.edge(x, y, x+step.dx, y+step.dy, step))
            x, y = x+step.dx, y+step.dy
            if not left_corridor and recovery_at is not None and (x, y) not in [(27, 28), (28, 28), (29, 28)]:
                self.assertLessEqual(i-recovery_at, 8)
                left_corridor = True
        self.fail('recorded target was not reached after recovery')
