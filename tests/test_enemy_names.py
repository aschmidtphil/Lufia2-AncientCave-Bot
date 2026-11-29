"""Localized enemy names from battle records, including saved DE observations."""
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EnemyNameTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.core = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.b = synthetic()

    def decode(self):
        return self.core.decode(lambda a: self.b[a])

    def battle(self, name=b'Kobold       '):
        self.b[0xA13] = 255
        put16(self.b, 0xA6E, 0x161B)
        self.b[0x161B:0x161B+13] = name
        self.b[0x161B+0x50] = self.b[0x1345] = 18
        put16(self.b, 0x161B+0x11, 22)
        put16(self.b, 0x161B+0x25, 62)

    def test_uses_localized_record_name_and_cross_checks_species(self):
        self.battle()
        enemy = self.decode().enemies[1]
        self.assertEqual(enemy.name, 'Kobold')
        self.assertTrue(enemy.name_valid)
        self.assertEqual(enemy.species_id, 18)
        self.assertTrue(enemy.species_valid)
        self.assertEqual(enemy.max_hp, 62)
        self.b[0x1345] = 19
        self.assertFalse(self.decode().enemies[1].species_valid)

    def test_unknown_font_bytes_and_empty_names_are_not_invented(self):
        self.battle(b'M\xF6tte        ')
        enemy = self.decode().enemies[1]
        self.assertFalse(enemy.name_valid)
        self.assertIn('F6', enemy.name_raw)
        self.b[0x161B] = 0
        self.assertFalse(self.decode().enemies[1].name_valid)

    def test_does_not_decode_stale_enemy_buffers_on_the_field(self):
        self.battle()
        self.b[0xA13] = 0
        self.assertEqual(len(self.decode().enemies), 0)
        self.assertFalse(self.decode().enemy_records_valid)

    def test_field_core_preview_is_explicitly_unvalidated(self):
        self.b[0x5FA+8] = 0x50
        self.b[0x622+8] = 0
        self.b[0x6BA+8], self.b[0x6E2+8] = 3, 1
        self.b[0x1F756:0x1F75C] = bytes([167, 167, 255, 255, 255, 255])
        preview = self.decode().field_encounters[1]
        self.assertEqual(preview.slot, 8)
        self.assertEqual(preview.ids[1], 167)
        self.assertIn('Lavaklotz', preview.names)
        self.assertTrue(preview.core_candidate)
        self.assertFalse(preview.validated)
        self.b[0xA13] = 255
        self.assertEqual(len(self.decode().field_encounters), 0)

    def test_zero_or_invalid_field_encounter_data_is_not_a_prediction(self):
        self.b[0x5FA+8] = 0x50
        self.assertEqual(len(self.decode().field_encounters), 0)
        self.b[0x1F756] = 240
        self.assertEqual(len(self.decode().field_encounters), 0)

    def test_saved_german_kobold_and_motte_records(self):
        cases = [('monitor_20261109_200250_000_mark_12179_WRAM.bin', 'Kobold', 18),
                 ('monitor_20261109_205049_000_mark_2857_WRAM.bin', 'Motte', 76)]
        for name, expected, species in cases:
            with self.subTest(snapshot=name):
                path = ROOT/'Lufia_RAM_Lab'/name
                if not path.exists():
                    self.skipTest('private captures not installed')
                self.b = path.read_bytes()
                enemy = self.decode().enemies[1]
                self.assertEqual(enemy.name, expected)
                self.assertTrue(enemy.name_valid)
                self.assertEqual(enemy.species_id, species)
                self.assertTrue(enemy.species_valid)

    def test_monitor_displays_names_and_retains_last_battle(self):
        self.lua.execute('''
            forms={texts={}};local n=0
            local function control() n=n+1;return n end
            forms.newform=control;forms.label=control;forms.textbox=control;forms.button=control
            forms.setproperty=function(...) end
            forms.settext=function(handle,text) forms.texts[handle]=text end
        ''')
        monitor_path = LUA/'lufia_live_monitor.lua'
        module = self.lua.eval("function(s,p) return assert(load(s,'@'..p))() end")(
            monitor_path.read_text(encoding='utf-8'), monitor_path.as_posix())
        monitor = module.new(self.lua.table_from({'read8': lambda a: self.b[a], 'frame': lambda: 0}))
        self.battle()
        monitor.tick(True)
        self.assertIn('Kobold', '\n'.join(self.lua.globals().forms.texts.values()))
        self.b[0xA13] = 0
        monitor.tick(True)
        shown = '\n'.join(self.lua.globals().forms.texts.values())
        self.assertIn('Kobold', shown)
        self.assertIn('Letzter beobachteter Kampf', shown)
        monitor.reset('test')
        self.assertIsNone(monitor.last_enemies)
