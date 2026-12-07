"""02.12.2026: Hydra-Farmen nur unter Nutzerbedingungen, Rueckzug nach Flucht (Schrittwahl)."""
import os
import unittest

from test_live_monitor import LUA, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BotPrefixTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        b = synthetic()
        put16(b, 0xBBE, 60)
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: b[a]})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        prefix = script.split('state.stair_retries=0', 1)[0]
        cwd = os.getcwd()
        os.chdir(LUA)
        try:
            self.api = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
                prefix+'\nreturn {opts=retreat_options,farm_ready=farm_ready,farm_battle=farm_battle,'
                       'core_slots=core_slots,state=state,CFG=CFG}')
        finally:
            os.chdir(cwd)
        self.t = self.lua.table_from


class HydraFarmTests(BotPrefixTests):
    """02.12. [Nutzer]: Hydras nur mit Eiszauber, 2 Todeswaffen, allen Figuren mit vollen KP, ohne Hydrastein."""
    def member(self, hp=100, mx=100, weapon=None, spells=(), mp=0, status=0):
        eq = [self.t({'id': weapon})] if weapon else []
        return self.t({'valid': True, 'hp': hp, 'max_hp': mx, 'status': status, 'mp': mp,
                       'equipment': self.t(eq), 'spells': self.t(list(spells))})

    def party(self, **over):
        rows = {'maxim': dict(weapon=0x045), 'artea': dict(weapon=0x07D, spells=(0x0B,), mp=40),
                'guy': {}, 'dekar': {}}
        for k, v in over.items():
            rows[k].update(v)
        return self.t({'party': self.t([self.member(**rows[k]) for k in ('dekar', 'guy', 'maxim', 'artea')]),
                       'inventory': self.t({})})

    def test_all_conditions_met(self):
        self.assertTrue(self.api.farm_ready(self.party()))

    def test_one_deadly_weapon_is_not_enough(self):
        self.assertFalse(self.api.farm_ready(self.party(artea=dict(weapon=None))))

    def test_no_ice_spell_or_no_mp(self):
        self.assertFalse(self.api.farm_ready(self.party(artea=dict(spells=()))))
        self.assertFalse(self.api.farm_ready(self.party(artea=dict(mp=2))))

    def test_everyone_needs_full_hp(self):
        self.assertFalse(self.api.farm_ready(self.party(guy=dict(hp=99))))
        self.assertFalse(self.api.farm_ready(self.party(dekar=dict(hp=0))))

    def encounters(self, ids):
        return self.lua.eval('function(l) return function() return l end end')(
            self.t([self.t({'slot': 9, 'ids': self.t(ids)})]))

    def test_hydras_only_hunted_when_ready(self):
        ready = self.api.core_slots(self.party(), self.encounters([151, 151]))
        self.assertTrue(ready[9].strict)
        weak = self.api.core_slots(self.party(guy=dict(hp=50)), self.encounters([151, 151]))
        self.assertIsNone(weak[9])

    def test_other_drop_targets_stay_but_without_deadly_exception(self):
        out = self.api.core_slots(self.party(guy=dict(hp=50)), self.encounters([84]))
        self.assertTrue(out[9].farm)
        self.assertFalse(out[9].strict)

    def test_no_flee_lock_without_full_hp_at_contact(self):
        o = self.party()
        self.api.state.decode = self.lua.eval('function(o) return function() return o end end')(o)
        ids = self.t([152, 152])
        self.api.state.farm_contact_ready = False
        self.assertFalse(self.api.farm_battle(ids))
        self.api.state.farm_contact_ready = True
        self.assertTrue(self.api.farm_battle(ids))
        self.assertFalse(self.api.farm_battle(self.t([84])))  # Krebs: keine Fluchtsperre mehr


class RetreatChoiceTests(BotPrefixTests):
    """02.12. [Nutzer]: nach der Flucht weg vom Trupp - nie neben einen Gegner, groesster Abstand."""
    def setUp(self):
        super().setUp()
        self.open = self.lua.eval('function() return true end')

    def threats(self, *pts, wide=False):
        return self.t([self.t({'x': x, 'y': y, 'wide': wide}) for x, y in pts])

    def best(self, x, y, threats, step_ok=None, last=None):
        opts = self.api.opts(x, y, threats, step_ok or self.open, last)
        return [o.dir.name for o in opts.values()]

    def scores(self, x, y, threats, last=None):
        opts = self.api.opts(x, y, threats, self.open, last)
        return {o.dir.name: o.score for o in opts.values()}

    def test_first_step_away_never_onto_or_next_to_enemy(self):
        # Gegner rechts daneben: links/oben/unten haben Abstand 2, rechts ist sein Feld
        self.assertEqual(set(self.best(10, 10, self.threats((11, 10)))), {'Left', 'Up', 'Down'})

    def test_dead_end_last(self):
        # vom Feld links (9,10) geht es nirgends weiter -> Sackgasse zuletzt
        ok = self.lua.eval("function(x,y,nx,ny,d) return not (x==9 and y==10) end")
        self.assertEqual(self.best(10, 10, self.threats((11, 10)), ok)[-1], 'Left')

    def test_prefers_larger_distance(self):
        # zwei Trupps oben links: weg nach unten/rechts
        names = self.best(10, 10, self.threats((10, 7), (7, 10)))
        self.assertIn(names[0], ('Down', 'Right'))
        self.assertIn(names[-1], ('Up', 'Left'))

    def test_never_next_to_another_group(self):
        # links steht ein anderer Trupp 2 Felder weiter: links waere direkt daneben -> verboten
        names = self.best(10, 10, self.threats((11, 10), (8, 10)))
        self.assertNotIn('Left', names)
        self.assertNotIn('Right', names)
        self.assertEqual(set(names), {'Up', 'Down'})

    def test_walls_respected(self):
        only_down = self.lua.eval("function(x,y,nx,ny,d) return d.name=='Down' end")
        self.assertEqual(self.best(10, 10, self.threats((11, 10)), only_down), ['Down'])

    def test_wide_enemy_second_tile_counts(self):
        # breiter Gegner auf (8,10)+(9,10) direkt links neben uns: nach links ginge es auf seinen 2. Platz
        names = self.best(10, 10, self.threats((8, 10), wide=True))
        self.assertNotIn('Left', names)
        self.assertEqual(set(names), {'Right', 'Up', 'Down'})

    def test_reverse_step_penalised(self):
        th = self.threats((10, 4))
        up = self.lua.eval("function() return {name='Up',dx=0,dy=-1} end")()
        a, b = self.scores(10, 10, th), self.scores(10, 10, th, up)
        self.assertEqual(b['Down'], a['Down'] - 150)
        self.assertEqual(b['Left'], a['Left'])


if __name__ == '__main__':
    unittest.main()
