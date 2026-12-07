"""29.11.2026: Relativ-Laeufer (Muster 0x1E/0x0D) im ersten Wegschritt, Hydrastein an Artea."""
import os
import unittest

from test_live_monitor import LUA, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class RelativeEnemyPredictionTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        b = synthetic()
        put16(b, 0xBBE, 60)
        self.b = b
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: b[a]})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        prefix = script.split('state.stair_retries=0', 1)[0]
        cwd = os.getcwd()
        os.chdir(LUA)
        try:
            self.api = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
                prefix+'\nreturn {risk=is_enemy_risk,CFG=CFG}')
        finally:
            os.chdir(cwd)

    def enemies(self, pattern):
        return self.lua.table_from([self.lua.table_from(
            {'x': 10, 'y': 10, 'slot': 8, 'dangerous': False, 'deadly': False, 'pattern': pattern})])

    def test_scorpion_moves_clockwise_into_our_path(self):
        # Skorpion (0x1E) auf (10,10) zieht im Uhrzeigersinn zu unserem Schritt.
        e = self.enemies(0x1E)
        # Schritt nach Rechts auf (12,9): Skorpion nach Unten (10,11), Abstand 4 -> frei.
        self.assertFalse(self.api.risk(12, 9, e, 2, False, 'Right'))
        # Schritt nach Unten auf (11,12): Skorpion nach Links (9,10), Abstand 4 -> frei.
        self.assertFalse(self.api.risk(11, 12, e, 2, False, 'Down'))
        # Schritt nach Rechts auf (10,12): Skorpion nach Unten (10,11), Abstand 1 -> Kontakt.
        self.assertTrue(self.api.risk(10, 12, e, 2, False, 'Right'))
        # Ohne Muster (gewoehnlicher Gegner) ist (10,12) mit Abstand 2 frei.
        self.assertFalse(self.api.risk(10, 12, self.enemies(0x0B), 2, False, 'Right'))
        # Ohne Schrittrichtung (spaetere Wegfelder) keine Vorhersage.
        self.assertFalse(self.api.risk(10, 12, e, 2, False, None))

    def test_troll_moves_opposite(self):
        # Troll (0x0D) zieht entgegengesetzt: Bot geht nach Oben auf (10,13) -> Troll nach Unten (10,11),
        # Abstand 2; Bot geht nach Oben auf (10,12) -> Troll (10,11) Abstand 1 = Kontakt.
        e = self.enemies(0x0D)
        self.assertTrue(self.api.risk(10, 12, e, 2, False, 'Up'))
        self.assertFalse(self.api.risk(10, 12, e, 2, False, 'Down'))  # Troll nach Oben (10,9)

    def test_iron_golem_dashes_along_its_row(self):
        # Eisengolem (0x15) auf (10,10): Schritt nach Unten auf (13,10) = gleiche Zeile, Abstand 3 ->
        # er stuermt 2 Felder auf (12,10) -> Kontakt. Auf (13,11) (andere Zeile) bleibt es frei.
        e = self.enemies(0x15)
        self.assertTrue(self.api.risk(13, 10, e, 2, False, 'Down'))
        self.assertFalse(self.api.risk(13, 11, e, 2, False, 'Right'))
        # Abstand 5 in der Zeile: nach dem Sturm noch 3 Felder -> frei.
        self.assertFalse(self.api.risk(15, 10, e, 2, False, 'Down'))
        # Bueffel (0x14) entsprechend in seiner Spalte.
        self.assertTrue(self.api.risk(10, 13, self.enemies(0x14), 2, False, 'Right'))

    def test_prediction_can_be_switched_off(self):
        self.api.CFG.PREDICT_RELATIVE_ENEMIES = False
        self.assertFalse(self.api.risk(10, 12, self.enemies(0x1E), 2, False, 'Right'))


@unittest.skipUnless(LuaRuntime, 'lupa required')
class HydraRockWearerTests(unittest.TestCase):
    def test_hydrastein_goes_to_artea(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        m = lua.execute((LUA/'lufia_item_data.lua').read_text(encoding='utf-8'))
        plan = lua.eval('''function(m)
            local items={[0x174]={id=0x174,slot=6,cursed=false,members=0xFF,stats={agl=20}}}
            local function member(id) return {id=id,valid=true,equipment={[5]={id=0},[6]={id=0}}} end
            local o={party={member(0),member(5),member(2),member(3)},inventory={[0x174]=1}}
            return m.plan_team(items,o,{weights={agl=1}})
        end''')(m)
        self.assertEqual(len(plan), 1)
        self.assertEqual(plan[1].char_id, 3)


if __name__ == '__main__':
    unittest.main()


@unittest.skipUnless(LuaRuntime, 'lupa required')
class AmbushGuardTests(RelativeEnemyPredictionTests):
    """02.12. [Nutzer]: Gegner, die mit unserer naechsten Aktion ziehen, bekommen fuer den ersten Schritt ein Feld
    mehr Abstand (Stufe 2/1); Stufe 0 bleibt unveraendert; Kloetze ausgenommen."""
    def mover(self, timer, pattern=0x0B, wide=False, core=False):
        return self.lua.table_from([self.lua.table_from(
            {'x': 10, 'y': 10, 'slot': 8, 'dangerous': False, 'deadly': False, 'pattern': pattern,
             'timer': timer, 'wide': wide, 'core': core})])

    def test_enemy_about_to_move_needs_distance_three(self):
        e = self.mover(1)
        self.assertTrue(self.api.risk(12, 10, e, 2, False, 'Right'))    # Abstand 2, er zieht gleich
        self.assertFalse(self.api.risk(13, 10, e, 2, False, 'Right'))   # Abstand 3
        self.assertTrue(self.api.risk(11, 10, e, 1, False, 'Right'))    # Stufe 1: nicht direkt daneben
        self.assertFalse(self.api.risk(12, 10, e, 1, False, 'Right'))
        self.assertFalse(self.api.risk(12, 10, e, 0, False, 'Right'))   # Stufe 0: Rueckfall unveraendert

    def test_standing_enemy_keeps_old_rule(self):
        e = self.mover(2)
        self.assertFalse(self.api.risk(12, 10, e, 2, False, 'Right'))
        self.assertTrue(self.api.risk(11, 10, e, 2, False, 'Right'))

    def test_only_first_step_and_cores_exempt(self):
        self.assertFalse(self.api.risk(12, 10, self.mover(1), 2, False, None))
        self.assertFalse(self.api.risk(12, 10, self.mover(1, core=True), 2, False, 'Right'))

    def test_wide_enemy_counts_both_tiles_and_dasher_in_row(self):
        self.assertTrue(self.api.risk(13, 10, self.mover(1, wide=True), 2, False, 'Right'))  # Abstand 2 zur rechten Haelfte
        self.assertTrue(self.api.risk(13, 10, self.mover(1, pattern=0x15), 2, False, 'Down'))  # Glotzer in der Zeile

    def test_toward_pattern_counts_as_mover_in_range(self):
        e = self.mover(2, pattern=0x13)  # Madhorse: in Reichweite 3 auf uns zu
        self.assertTrue(self.api.risk(12, 10, e, 2, False, 'Right'))
