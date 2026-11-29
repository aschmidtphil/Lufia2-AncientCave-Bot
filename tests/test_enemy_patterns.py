"""29.11.2026: Bewegungsmuster-Kennzahl 7E:070A+Platz und Datenmodul lufia_enemy_patterns.lua."""
import glob
import unittest
from pathlib import Path

try:
    from lupa import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT/'Lua Skripte'
LAB = ROOT/'Lufia_RAM_Lab'


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EnemyPatternTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.execute((LUA/'lufia_enemy_patterns.lua').read_text(encoding='utf-8'))

    def test_module_contents(self):
        self.assertEqual(sum(1 for _ in self.m.patterns), 33)
        self.assertTrue(self.m.species[178].fast)          # Ninja
        self.assertTrue(self.m.species[179].fast)          # Meuchler (Asashin)
        self.assertTrue(self.m.species[167].death_immune)  # Lavaklotz (Red Core)
        self.assertFalse(self.m.species[178].death_immune)
        self.assertEqual(self.m.patterns[0x0C].cat, 'Player-Oriented Movement')  # Meuchler: 2 Schritte

    def test_pattern_byte_matches_a_group_member_in_recorded_floors(self):
        files = sorted(glob.glob(str(LAB/'*_actors.bin')))[:200]
        if not files:
            self.skipTest('keine privaten RAM-Abzuege')
        sprite_pattern = {}
        for addr, p in self.m.patterns.items():
            for s in str(p.sprites).split(','):
                sprite_pattern[s] = addr
        known = set(self.m.patterns.keys())
        checked = 0
        for f in files:
            enc_path = Path(f.replace('_actors.bin', '_field_encounters_candidate.bin'))
            if not enc_path.exists():
                continue
            a, enc = Path(f).read_bytes(), enc_path.read_bytes()
            if len(a) < 512:
                continue
            for slot in range(8, 40):
                actor = a[0x05FA-0x5F0+slot]
                if a[0x0622-0x5F0+slot] != 0 or not 0x50 <= actor < 0x70:
                    continue
                if 10*(actor-0x50) >= len(enc) or enc[10*(actor-0x50)] in (0, 255):
                    continue
                self.assertIn(a[0x070A-0x5F0+slot], known, f)
                checked += 1
        self.assertGreater(checked, 100)


if __name__ == '__main__':
    unittest.main()
