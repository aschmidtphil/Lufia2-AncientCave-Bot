"""03.12.2026: Flucht-Wiederholung nur bei gewinnbaren Trupps; Klotz-Trupps nie per Kampfmodell toedlich."""
import unittest

from test_live_monitor import LuaRuntime
import test_deep_mode as tdm


@unittest.skipUnless(LuaRuntime, 'lupa required')
class FleeRepeatWipeTests(unittest.TestCase):
    setUp = tdm.DeepBotTests.setUp

    def mem(self, sid, battles, wipes):
        self.bot.state.blog.memory[sid] = self.lua.table_from(
            {'battles': battles, 'wipes': wipes, 'dmg': 1.0, 'aoe': 0, 'actions': 1, 'max_hit': 0.1, 'name': 'x'})

    def rate(self, *ids):
        return self.bot.state.group_wipe_rate(self.lua.table_from(list(ids)))

    def test_worst_species_counts(self):
        self.mem(250, 19, 7)      # wie Gigatruhe: 37 %
        self.mem(251, 100, 1)
        self.assertAlmostEqual(self.rate(251, 250, 251), 7 / 19)
        self.assertGreaterEqual(self.rate(250), self.bot.CFG.FLEE_REPEAT_MAX_WIPES)
        self.assertLess(self.rate(251), self.bot.CFG.FLEE_REPEAT_MAX_WIPES)

    def test_unknown_or_too_few_battles_is_nil(self):
        self.mem(252, 2, 2)       # unter DANGER_MIN_BATTLES
        self.assertIsNone(self.rate(252))
        self.assertIsNone(self.rate(253))

    def test_pure_core_group_skips_model(self):
        # Reine Klotz-Trupps: Modell liefert nichts, auch wenn die Gruppe gueltig waere (Pruefung vor dem RAM-Lesen).
        self.assertTrue(self.bot.CFG.HUNT_CORE_IDS_SET[170])
        self.assertIsNone(self.bot.state.model_fight(self.lua.table_from([170, 170, 169])))


if __name__ == '__main__':
    unittest.main()
