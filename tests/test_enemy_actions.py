"""01.12.: Gegneraktionen/Drops aus der AC Reference (generiertes Datenmodul)."""
import unittest

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EnemyActionsTests(unittest.TestCase):
    def setUp(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = lua.execute((LUA/'lufia_enemy_actions.lua').read_text(encoding='utf-8'))

    def test_asashin_has_instant_death_action(self):
        a = self.m.actions[179]
        death = [x for x in a.list.values() if x.status == 'Death']
        self.assertEqual(len(death), 1)
        self.assertAlmostEqual(death[0].p, 0.12)
        self.assertAlmostEqual(death[0].schance, 0.8)

    def test_hydra_drops_hidora_rock_and_probabilities_sum_to_one(self):
        self.assertIn('Hidora Rock', [d.item for d in self.m.drops[151].values()])
        for i, a in self.m.actions.items():
            ps = [x.p for x in a.list.values() if x.p is not None]
            if ps:
                self.assertAlmostEqual(sum(ps), 1.0, places=2, msg=a.en)


if __name__ == '__main__':
    unittest.main()
