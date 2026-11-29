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

    def test_clear_mode_hunts_far_normal_enemy_until_floor_20_only(self):
        self.enemy(9, 20, 80, [18])  # 60 Schritte > HUNT_MAX_STEPS
        c = self.run_choose(18)
        self.assertEqual((c.slot, c.clear), (9, True))
        self.assertIsNone(self.run_choose(21))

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
