"""Hidden healing tile: header position 0x1E6AD/AE, policy helpers. No emulator."""
from pathlib import Path
import importlib.util
import unittest

from test_live_monitor import LuaRuntime, ROOT

spec = importlib.util.spec_from_file_location(
    'replay_floor_route', ROOT/'Python Skripte'/'replay_floor_route.py')
replay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(replay)

DE_CASE = ROOT/'Lufia_RAM_Lab'/'run_20261108_224947'  # DE: heal observed at (9,75)


def put16(b, a, v):
    b[a], b[a+1] = v & 0xFF, v >> 8


def set_party(buf, hps, maxs, ids=(0, 5, 1, 3)):
    buf[0xA7A] = len(ids)
    for i, (ident, hp, mx) in enumerate(zip(ids, hps, maxs)):
        p = 0xBAD+ident*0xBE
        buf[0xA7B+i] = ident
        put16(buf, 0xA80+2*i, p)
        put16(buf, p+0x11, hp)
        put16(buf, p+0x25, mx)
        buf[p+0x0F] = 4 if hp == 0 else 0


def room_map():
    """Small room x=10..20, y=10..14, grass at (15,12), spawn (10,12), stairs (20,12)."""
    b = bytearray(131072)
    for y in range(0, 30):
        for x in range(0, 40):
            b[0x4000+96*y+x] = 0x30
    for y in range(10, 15):
        for x in range(10, 21):
            b[0x4000+96*y+x] = 0x00
    b[0x4000+96*12+15] = 0x08
    b[0x6BA], b[0x6E2] = 10, 12
    b[0x1E6A9], b[0x1E6AA] = 10, 12
    b[0x1E6AB], b[0x1E6AC] = 20, 12
    b[0x1E6AD], b[0x1E6AE] = 15, 12
    b[0x6A] = 0x83
    return b


@unittest.skipUnless(LuaRuntime, 'lupa required')
class HealTileTests(unittest.TestCase):
    def load(self, buf):
        bot = replay.load_bot(buf, 'lufia_ahnenhoehlen_bot_v1_7_9.lua', [])
        bot.scan_doors()
        bot.scan_bounds()
        return bot

    def test_header_position_on_grass_is_a_target(self):
        b = room_map()
        set_party(b, [30, 100, 40, 80], [62, 102, 45, 81])
        bot = self.load(b)
        self.assertEqual(bot.heal_tile()[:2], (15, 12))
        self.assertEqual(bot.heal_tile_needed(), 'member_low')
        path, _ = bot.route(10, 12, 15, 12)
        self.assertEqual(len(path), 5)

    def test_no_entry_or_foreign_tile_is_ignored(self):
        for pos, tile_value, reason in (((0xFF, 0xFF), None, 'none'),
                                         ((15, 12), 0x03, 'unexpected_tile'),
                                         ((0, 0), None, 'invalid_position')):
            with self.subTest(reason=reason):
                b = room_map()
                b[0x1E6AD], b[0x1E6AE] = pos
                if tile_value is not None:
                    b[0x4000+96*12+15] = tile_value
                bot = self.load(b)
                self.assertEqual(bot.heal_tile(), (None, reason))

    def test_cut_grass_floor_still_counts_and_used_tile_does_not(self):
        b = room_map()
        b[0x4000+96*12+15] = 0x00
        bot = self.load(b)
        hx, hy, key = bot.heal_tile()
        self.assertEqual((hx, hy), (15, 12))
        bot.state.heal_tiles_used[key] = True
        self.assertEqual(bot.heal_tile(), (None, 'used'))

    def test_need_ignores_fallen_members_and_full_party(self):
        b = room_map()
        set_party(b, [62, 0, 45, 81], [62, 102, 45, 81])  # only a fallen member is missing HP
        bot = self.load(b)
        self.assertIsNone(bot.heal_tile_needed())
        set_party(b, [50, 90, 40, 70], [62, 102, 45, 81])  # 85 %, nobody under 50 %
        self.assertIsNone(bot.heal_tile_needed())
        set_party(b, [40, 60, 30, 50], [62, 102, 45, 81])  # 62 % < 75 %
        self.assertEqual(bot.heal_tile_needed(), 'party_low')

    @unittest.skipUnless(Path(f'{DE_CASE}_floor_07_cave_header.bin').exists(), 'private DE run unavailable')
    def test_german_observed_heal_tile_is_found_from_header(self):
        b = replay.load_snapshot(str(DE_CASE), 7)
        b[0x6BA], b[0x6E2] = b[0x1E6A9], b[0x1E6AA]
        # Party state at the observed heal: Dekar 38/102, Selan 2/45 (DE trace, 9 Nov).
        set_party(b, [0, 38, 2, 0], [62, 102, 45, 81])
        bot = self.load(b)
        self.assertEqual(bot.heal_tile()[:2], (9, 75))
        self.assertEqual(bot.tile(9, 75), 0x08)
        self.assertEqual(bot.heal_tile_needed(), 'member_low')
        path, _ = bot.route(8, 75, 9, 75)
        self.assertEqual([path[i+1].name for i in range(len(path))], ['Right'])
