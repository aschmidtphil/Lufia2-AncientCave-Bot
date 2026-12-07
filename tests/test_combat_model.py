"""01.12.: Kampfmodell (Formeln der AC Reference), Zielplan fuer Todeswaffen, Zauber nach Toetungsschwelle."""
import unittest

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class CombatModelTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.execute((LUA/'lufia_combat_model.lua').read_text(encoding='utf-8'))
        self.data = self.lua.execute((LUA/'lufia_enemy_actions.lua').read_text(encoding='utf-8'))
        self.t = self.lua.table_from

    def enemies(self, rows):
        return self.t([self.t({'slot': s, 'species': sp, 'hp': hp, 'max_hp': mx}) for s, sp, hp, mx in rows])

    def actors(self, rows):
        return self.t([self.t({'id': i, 'deadly': d}) for i, d in rows])

    # Eingabereihenfolge Dekar(5), Guy(2), Maxim(0, Todesschwert), Artea(3, Todesrute)
    ORDER = [(5, False), (2, False), (0, True), (3, True)]

    def test_user_example_round_one_and_two(self):
        # A B C D voll: Maxim und Artea je ein anderer Gegner, Dekar und Guy gemeinsam ein dritter.
        en = self.enemies([(0, 18, 60, 60), (1, 18, 60, 60), (2, 18, 60, 60), (3, 18, 60, 60)])
        plan, focus = self.m.target_plan(self.actors(self.ORDER), en, None, None)
        p = dict(plan.items())
        self.assertNotEqual(p[0], p[3])
        self.assertEqual(p[5], p[2])
        self.assertEqual(p[5], focus)
        self.assertNotIn(focus, (p[0], p[3]))
        # Runde 2: Arteas Ziel ist tot, der Fokus angeschlagen. Maxim bleibt bei seinem (vollen) Ziel,
        # Artea nimmt einen anderen vollen, Dekar/Guy bleiben am angeschlagenen.
        last = self.t({0: p[0], 3: p[3]})
        rows = []
        for s in range(4):
            hp = 0 if s == p[3] else (30 if s == focus else 60)
            rows.append((s, 18, hp, 60))
        plan2, focus2 = self.m.target_plan(self.actors(self.ORDER), self.enemies(rows), None, last)
        q = dict(plan2.items())
        self.assertEqual(q[0], p[0])
        self.assertNotIn(q[3], (p[3], p[0], focus))
        self.assertEqual((q[5], q[2], focus2), (focus, focus, focus))

    def test_deadly_never_on_immune_and_normals_prefer_immune(self):
        immune = self.lua.eval('function(s) return s==99 end')
        en = self.enemies([(0, 99, 100, 100), (1, 18, 60, 60), (2, 18, 60, 60)])
        plan, focus = self.m.target_plan(self.actors(self.ORDER), en, immune, None)
        p = dict(plan.items())
        self.assertEqual(focus, 0)
        self.assertEqual({p[0], p[3]}, {1, 2})

    def test_damaged_enemies_only_after_full_ones(self):
        en = self.enemies([(0, 18, 20, 60), (1, 18, 60, 60)])
        plan, _ = self.m.target_plan(self.actors([(0, True)]), en, None, None)
        self.assertEqual(dict(plan.items())[0], 1)

    def test_magic_formula_and_split(self):
        # (INT + POWER) * EM * DM / 2 - MGR / 4: Donner (480), INT 100, 1 Ziel, MGR 40 -> 290 - 10 = 280
        self.assertEqual(self.m.magic_damage(100, 480, 1, 40, 1), 280)
        # 4 Ziele: 44,4 %
        self.assertEqual(self.m.magic_damage(100, 480, 1, 0, 4), int(580 * 0.444 / 2))
        self.assertEqual(self.m.magic_damage(100, 480, 0, 0, 1), 0)  # immun

    def test_cheapest_spell_that_kills_all(self):
        spells = self.t([self.t({'id': 0x0B, 'mp': 20, 'power': 420, 'element': 'Ice'}),
                         self.t({'id': 0x0A, 'mp': 8, 'power': 140, 'element': 'Ice'})])
        en = self.t([self.t({'species': 167, 'hp': 10}), self.t({'species': 167, 'hp': 10})])
        stats = self.lua.eval('function(d) return function(s) return d.stats[s] end end')(self.data)
        pick = self.m.pick_spell(80, spells, en, stats, None)
        self.assertEqual((pick.id, pick.all), (0x0A, True))

    def test_physical_back_row_and_block(self):
        self.assertEqual(self.m.phys_damage(200, 1, 40, 0, 0, False), 90)
        self.assertEqual(self.m.phys_damage(200, 1, 40, 0, -0.25, False), 67)
        self.assertEqual(self.m.phys_damage(200, 1, 40, 0, 0, True), 56)

    def test_fight_estimate_marks_hydra_group_more_dangerous_than_kobolds(self):
        party = self.t([self.t({'hp': 400, 'max_hp': 400, 'atp': 200, 'dfp': 120, 'mgr': 60, 'back': i >= 2,
                                'deadly': False}) for i in range(4)])
        kob = self.m.fight(self.t([self.t({'species': 18, 'hp': 62})] * 3), party, self.data.actions, self.data.stats, None)
        hyd = self.m.fight(self.t([self.t({'species': 151, 'hp': 631})] * 2), party, self.data.actions, self.data.stats, None)
        self.assertLess(kob.loss, 0.1)
        self.assertGreater(hyd.loss, kob.loss * 5)

    def test_asashin_has_death_risk(self):
        party = self.t([self.t({'hp': 300, 'max_hp': 300, 'atp': 150, 'dfp': 100, 'mgr': 50, 'back': False,
                                'deadly': False})] * 4)
        r = self.m.enemy_round(179, party, self.data.actions, self.data.stats)
        self.assertAlmostEqual(r.death, 0.12 * 0.8, places=3)


if __name__ == '__main__':
    unittest.main()
