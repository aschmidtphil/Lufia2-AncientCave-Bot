"""Oertlich begrenzte Oberrand-Ergaenzung: Gras 18 und Truhe unter dem 10-Rand.

Synthetische Karten pruefen die Regel ohne private Daten. Liegt der private
Etage-20-Snapshot aus run_20261111_174655 vor, wird zusaetzlich der echte
Fehlerfall wiedergegeben.
"""
from pathlib import Path
import importlib.util
import unittest

from test_live_monitor import LuaRuntime, ROOT

spec = importlib.util.spec_from_file_location(
    'replay_floor_route', ROOT / 'Python Skripte' / 'replay_floor_route.py')
replay = importlib.util.module_from_spec(spec)
if LuaRuntime:
    spec.loader.exec_module(replay)

WALL = 0x30
SNAPSHOT = ROOT / 'Lufia_RAM_Lab' / 'run_20261111_174655'
PORTAL_SNAPSHOT = ROOT / 'Lufia_RAM_Lab' / 'run_20261113_190517'


def corridor_map(grass=True, chest=True, regular_neighbour=True):
    """Gang y=11 (x=15..19), Oberrand y=10, Truhe an der Raummuendung (20,11)."""
    b = bytearray(131072)
    for i in range(96 * 84):
        b[0x4000 + i] = WALL
    for x in range(14, 26):
        b[0x4000 + 10 * 96 + x] = 0x10           # Oberrandreihe
    for x in range(15, 20):
        b[0x4000 + 11 * 96 + x] = 0x00           # einreihiger Gang
    for y in range(11, 16):
        for x in range(20, 25):
            b[0x4000 + y * 96 + x] = 0x00        # Raum rechts
    if grass:
        b[0x4000 + 10 * 96 + 19] = 0x18
    if chest:
        b[0x4000 + 11 * 96 + 20] = 0x03
    if not regular_neighbour:
        # Kein regulaerer Oberrand rechts der Truhe: Raumboden darunter entfernen.
        for x in range(21, 26):
            b[0x4000 + 11 * 96 + x] = WALL
            b[0x4000 + 12 * 96 + x] = 0x00
    b[0x6BA], b[0x6E2] = 15, 11
    b[0x1E6A9], b[0x1E6AA] = 15, 11
    b[0x1E6AB], b[0x1E6AC] = 23, 14
    b[0x6A] = 0x83
    return b


@unittest.skipUnless(LuaRuntime, 'lupa required')
class TopEdgeRouteTests(unittest.TestCase):
    def route(self, buf, extensions=True, edge_walls=False):
        # 19.11.: diese Faelle dokumentieren das alte Wandmodell (EDGE_WALLS aus);
        # das neue Kantenwand-Modell wird unten gesondert geprueft.
        logs = []
        bot = replay.load_bot(buf, 'lufia_ahnenhoehlen_bot_v1_7_9.lua', logs)
        bot.CFG.TOP_EDGE_LOCAL_EXTENSIONS = extensions
        bot.CFG.EDGE_WALLS = edge_walls
        bot.scan_doors()
        bot.scan_bounds()
        x, y = buf[0x6BA], buf[0x6E2]
        path, _ = bot.route(x, y, buf[0x1E6AB], buf[0x1E6AC])
        if path is None:
            return None, bot
        cells = []
        for i in range(len(path)):
            d = path[i + 1]
            x, y = x + d.dx, y + d.dy
            cells.append((x, y))
        return cells, bot

    def test_previous_rule_has_no_path_past_chest(self):
        cells, _ = self.route(corridor_map(), extensions=False)
        self.assertIsNone(cells)

    def test_local_extension_walks_top_edge_around_chest(self):
        cells, _ = self.route(corridor_map())
        self.assertIsNotNone(cells)
        self.assertIn((19, 10), cells)   # Gras auf Oberrand
        self.assertIn((20, 10), cells)   # Oberrand ueber Truhe
        self.assertNotIn((20, 11), cells)  # Truhe selbst bleibt gesperrt
        i = cells.index((20, 10))
        self.assertEqual(cells[i + 1], (21, 10))
        # Abstieg vom Oberrand nur senkrecht auf Raumboden rechts der Truhe.
        down = [c for c in cells if c[1] == 11 and c[0] >= 21]
        self.assertTrue(down)
        j = cells.index(down[0])
        self.assertEqual(cells[j - 1], (down[0][0], 10))

    def test_grass_alone_and_chest_alone(self):
        self.assertIsNotNone(self.route(corridor_map(grass=False))[0])
        self.assertIsNotNone(self.route(corridor_map(chest=False))[0])

    def test_extensions_need_regular_top_edge_neighbour(self):
        _, bot = self.route(corridor_map(regular_neighbour=False))
        self.assertFalse(bot.top_edge_10(20, 10))   # Truhe ohne regulaeren Nachbarn
        _, bot = self.route(corridor_map())
        self.assertTrue(bot.top_edge_10(19, 10))
        self.assertTrue(bot.top_edge_10(20, 10))

    def test_no_vertical_pass_through_grass_wall_row(self):
        buf = corridor_map(chest=False)
        for x in range(14, 26):
            buf[0x4000 + 9 * 96 + x] = 0x00      # Raum oberhalb der Wandreihe
        _, bot = self.route(buf)
        up = [d for d in (bot.DIRS[i] for i in range(1, 5)) if d.name == 'Up'][0]
        self.assertFalse(bot.edge_allowed(19, 10, 19, 9, up))
        down = [d for d in (bot.DIRS[i] for i in range(1, 5)) if d.name == 'Down'][0]
        self.assertFalse(bot.edge_allowed(19, 9, 19, 10, down))

    def test_unrelated_zero_and_ten_tiles_stay_closed(self):
        _, bot = self.route(corridor_map())
        self.assertFalse(bot.top_edge_10(30, 30))   # Wandfuellung
        self.assertFalse(bot.top_edge_10(14, 11))

    @unittest.skipUnless(Path(f'{SNAPSHOT}_floor_20_field_grid.bin').is_file(),
                         'privater Etage-20-Snapshot fehlt')
    def test_private_floor20_snapshot_has_route(self):
        buf = replay.load_snapshot(str(SNAPSHOT), 20)
        self.assertIsNone(self.route(buf, extensions=False)[0])
        buf = replay.load_snapshot(str(SNAPSHOT), 20)
        cells, _ = self.route(buf)
        self.assertIsNotNone(cells)
        for cell in [(25, 21), (26, 21), (27, 21), (27, 22), (26, 29), (26, 32)]:
            self.assertIn(cell, cells)
        self.assertEqual(cells[-1], (8, 63))

    @unittest.skipUnless(Path(f'{PORTAL_SNAPSHOT}_floor_01_field_grid.bin').is_file(),
                         'privater Portal/Truhe-Snapshot vom 13.11. fehlt')
    def test_private_chest_under_bottom_portal_has_route(self):
        # DE 13.11.: Truhe (38,34) unter Portal (38,33) sperrte den Treppenraum (stop_no_path).
        buf = replay.load_snapshot(str(PORTAL_SNAPSHOT), 1)
        self.assertIsNone(self.route(buf, extensions=False)[0])
        buf = replay.load_snapshot(str(PORTAL_SNAPSHOT), 1)
        cells, bot = self.route(buf)
        self.assertIsNotNone(cells)
        for cell in [(37, 33), (38, 33), (39, 33), (39, 34)]:
            self.assertIn(cell, cells)
        self.assertNotIn((38, 34), cells)  # die Truhe selbst wird nie betreten
        self.assertEqual(cells[-1], (38, 45))
        # Ohne Truhe darunter bleibt ein Portal seitlich gesperrt (enge Freigabe).
        self.assertFalse(bot.top_edge_10(38, 33))


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EdgeWallRouteTests(unittest.TestCase):
    """19.11.: Kantenwaende loesen die frueheren 'kein Pfad'-Faelle ohne Sonderregeln."""
    route = TopEdgeRouteTests.route


    def test_synthetic_corridor_passes_chest_on_top_edge_row(self):
        cells, _ = self.route(corridor_map(), extensions=False, edge_walls=True)
        self.assertIsNotNone(cells)
        self.assertNotIn((20, 11), cells)  # Truhe nie betreten
        self.assertEqual(cells[-1], (23, 14))

    def test_wall_bits_block_only_their_edge(self):
        _, bot = self.route(corridor_map(), edge_walls=True)
        up = self.lua_dir(bot, 0, -1); left = self.lua_dir(bot, -1, 0)
        self.assertFalse(bot.edge_allowed(16, 10, 16, 9, up))       # 10: Oberkante zu
        self.assertTrue(bot.edge_allowed(16, 10, 17, 10, self.lua_dir(bot, 1, 0)))
        self.assertTrue(bot.edge_allowed(16, 11, 16, 10, up))       # von unten hinein
        self.assertFalse(bot.edge_allowed(30, 30, 29, 30, left))    # 30: linke Kante zu

    def lua_dir(self, bot, dx, dy):
        for d in bot.DIRS.values():
            if d.dx == dx and d.dy == dy:
                return d

    @unittest.skipUnless(Path(f'{SNAPSHOT}_floor_20_field_grid.bin').is_file(),
                         'privater Etage-20-Snapshot fehlt')
    def test_private_floor20_snapshot_edge_walls(self):
        buf = replay.load_snapshot(str(SNAPSHOT), 20)
        cells, _ = self.route(buf, extensions=False, edge_walls=True)
        self.assertIsNotNone(cells)
        self.assertEqual(cells[-1], (8, 63))

    @unittest.skipUnless(Path(f'{PORTAL_SNAPSHOT}_floor_01_field_grid.bin').is_file(),
                         'privater Portal/Truhe-Snapshot vom 13.11. fehlt')
    def test_private_portal_snapshot_edge_walls(self):
        buf = replay.load_snapshot(str(PORTAL_SNAPSHOT), 1)
        cells, _ = self.route(buf, extensions=False, edge_walls=True)
        self.assertIsNotNone(cells)
        self.assertNotIn((38, 34), cells)
        self.assertEqual(cells[-1], (38, 45))


def detour_map():
    """26.11.: Raum x 13..35, y 3..22; Trennwand x=22 mit Durchgang bei y=7 (direkt) und y=22 (Umweg)."""
    b = bytearray(131072)
    for i in range(96 * 84):
        b[0x4000 + i] = WALL
    for y in range(3, 23):
        for x in range(13, 36):
            b[0x4000 + y * 96 + x] = 0x00
    for y in range(3, 22):
        if y != 7:
            b[0x4000 + y * 96 + 22] = WALL
    b[0x6BA], b[0x6E2] = 15, 7
    b[0x1E6A9], b[0x1E6AA] = 15, 7
    b[0x1E6AB], b[0x1E6AC] = 30, 7
    b[0x622 + 9] = 0                       # aktiver Feld-Slot 9 = toedlicher Trupp hinter dem Durchgang
    b[0x6BA + 9], b[0x6E2 + 9] = 23, 7
    b[0x6A] = 0x83
    return b


@unittest.skipUnless(LuaRuntime, 'lupa required')
class DeadlyDetourTests(unittest.TestCase):
    def cells(self, deadly):
        buf = detour_map()
        logs = []
        bot = replay.load_bot(buf, 'lufia_ahnenhoehlen_bot_v1_7_9.lua', logs)
        bot.CFG.EDGE_WALLS = False
        bot.state.enemy_danger = lambda i: (0.8, True, deadly) if i == 9 else (None, False, False)
        bot.scan_doors()
        bot.scan_bounds()
        path, _ = bot.route(15, 7, 30, 7)
        self.assertIsNotNone(path, logs[-5:])
        x, y, out = 15, 7, []
        for i in range(len(path)):
            d = path[i + 1]
            x, y = x + d.dx, y + d.dy
            out.append((x, y))
        return out

    def test_route_goes_around_deadly_group_when_detour_exists(self):
        # Gefaehrlich, aber nicht toedlich: kurzer Weg durch den Durchgang (alte Abwaegung).
        self.assertIn((22, 7), self.cells(deadly=False))
        # Toedlich: der ~30 Schritte laengere Weg unten herum.
        cells = self.cells(deadly=True)
        self.assertNotIn((22, 7), cells)
        self.assertIn((22, 22), cells)


@unittest.skipUnless(LuaRuntime, 'lupa required')
class GrassDoorTests(unittest.TestCase):
    def test_door_with_grass_tile_is_recognised(self):
        # 26.11. [DE, Lauf 084955 Etage 50]: Tuer B bei x=20,y=35 mit Gras 0x28 auf (21,38) fehlte.
        b = bytearray(131072)
        for i in range(96 * 84):
            b[0x4000 + i] = 0x00
        for i, (left, right) in enumerate([(0x20, 0x30), (0x20, 0x20), (0x30, 0x20), (0x20, 0x28)]):
            b[0x4000 + (35 + i) * 96 + 20] = left
            b[0x4000 + (35 + i) * 96 + 21] = right
        for x in range(10, 40):
            b[0x4000 + 20 * 96 + x] = 0x10       # etwas Struktur fuer die Kartenregion
            b[0x4000 + 50 * 96 + x] = 0x10
        b[0x6BA], b[0x6E2] = 20, 40
        b[0x1E6AB], b[0x1E6AC] = 20, 30
        b[0x6A] = 0x83
        logs = []
        bot = replay.load_bot(b, 'lufia_ahnenhoehlen_bot_v1_7_9.lua', logs)
        bot.CFG.EDGE_WALLS = True
        bot.scan_doors()
        doors = [(d.x, d.y, d.kind) for d in bot.state.doors.values()]
        self.assertIn((20, 35, 'B'), doors)
