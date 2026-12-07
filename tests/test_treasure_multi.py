"""02.12.2026: Schatzraeume meiden (ausser Unverzichtbarem) und nie zwei Trupps auf einmal."""
import os
import unittest

from test_live_monitor import LUA, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class TreasureRoomTests(unittest.TestCase):
    """[Nutzer]: Raeume mit vielen Truhen meiden, ausser Todeswaffe/Dekarschwert/Heil-/Lebezauber fehlen."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.loot = load((LUA/'lufia_loot.lua').read_text(encoding='utf-8'))
        self.values = load((LUA/'lufia_loot_values.lua').read_text(encoding='utf-8'))
        self.t = self.lua.table_from

    def chests(self, pts, kinds=None):
        rows = []
        for i, (x, y) in enumerate(pts):
            kind, cid = (kinds or {}).get(i, ('item', 0x09))
            rows.append(self.t({'index': i, 'x': x, 'y': y, 'valid': True, 'open': False, 'kind': kind, 'id': cid,
                                'blue': False}))
        return self.t(rows)

    def rooms(self, pts):
        return [dict(r.items()) for r in self.loot.treasure_rooms(self.chests(pts), self.values.treasure_room).values()]

    # Schatzraum aus run_20261111_174655 Etage 7 (6 Truhen in einem Raum, 2 verstreut)
    FLOOR7 = [(19, 28), (20, 32), (14, 33), (17, 32), (15, 31), (14, 32), (29, 30), (12, 44)]

    def test_scattered_chests_are_no_room(self):
        self.assertEqual(self.rooms([(10, 10), (30, 12), (50, 40), (20, 60), (70, 20)]), [])
        self.assertEqual(self.rooms([(10, 10), (12, 11), (11, 13)]), [])  # drei Truhen: kein Schatzraum

    def test_dense_room_found_with_margin(self):
        rooms = self.rooms(self.FLOOR7)
        self.assertEqual(len(rooms), 1)
        r = rooms[0]
        # (19,28) hat nur 2 Nachbarn <= 6 - liegt aber im Rechteck (Rand 3) und zaehlt damit zum Raum
        self.assertEqual(r['n'], 5)
        self.assertEqual((r['x1'], r['x2'], r['y1'], r['y2']), (11, 23, 28, 36))
        rooms = self.loot.treasure_rooms(self.chests(self.FLOOR7), self.values.treasure_room)
        self.assertIsNotNone(self.loot.in_room(rooms, 19, 28))
        self.assertIsNone(self.loot.in_room(rooms, 29, 30))
        self.assertIsNone(self.loot.in_room(rooms, 12, 44))

    def test_two_separate_rooms(self):
        a = [(10, 10), (12, 10), (10, 12), (12, 12)]
        b = [(60, 50), (62, 50), (60, 52), (62, 52)]
        self.assertEqual(len(self.rooms(a + b)), 2)

    def party(self, spells=(), equipment=(), inventory=None):
        return self.t({'party': self.t([self.t({'id': 0, 'valid': True, 'hp': 100, 'max_hp': 100, 'status': 0,
                                                'mp': 50, 'extended_valid': True,
                                                'spells': self.t(list(spells)),
                                                'equipment': self.t([self.t({'id': e}) for e in equipment])})]),
                       'inventory': self.t(inventory or {})})

    def must(self, o, kind, cid):
        return self.loot.must_have(o, self.t({'kind': kind, 'id': cid}), self.values)

    def test_must_have_only_while_missing(self):
        o = self.party()
        self.assertTrue(self.must(o, 'item', 0x07D))         # Todesrute, noch keine Todeswaffe
        self.assertTrue(self.must(o, 'item', 0x054))         # Dekarschwert
        self.assertTrue(self.must(o, 'spell', 0x1A))         # Heilzauber, keiner bekannt
        self.assertTrue(self.must(o, 'spell', 0x1E))         # Lebezauber, keiner bekannt
        self.assertFalse(self.must(o, 'item', 0x09))         # Heilsirup: nicht unverzichtbar
        self.assertFalse(self.must(o, 'spell', 0x0B))        # Frostfee: nicht unverzichtbar
        armed = self.party(spells=(0x19, 0x1D), equipment=(0x045,), inventory={0x054: 1})
        self.assertFalse(self.must(armed, 'item', 0x07D))    # schon eine Todeswaffe
        self.assertFalse(self.must(armed, 'item', 0x054))
        self.assertFalse(self.must(armed, 'spell', 0x1B))    # schon ein Heilzauber
        self.assertFalse(self.must(armed, 'spell', 0x1E))    # schon ein Lebezauber

    def choose_why(self, o, chests):
        o.phase, o.party_valid, o.chests_valid = 'field_candidate', True, True
        o.x, o.y, o.sx, o.sy, o.floor_raw, o.signature, o.loot_floor = 30, 40, 40, 40, 21, 'sig', 20
        o.chests = chests
        routes = {}
        for c in chests.values():
            routes[c.index] = self.t({'path': self.t([self.t({'dx': 1, 'dy': 0})]), 'detour': 4, 'near': 0,
                                      'enemies_near': 0, 'on': 0, 'enemies_on': 0, 'steps': 3, 'x': c.x, 'y': c.y + 1})
        a = self.t({'direct': 10, 'x': 30, 'y': 40, 'signature': 'sig', 'floor_raw': 21, 'chests': self.t(routes)})
        mem = self.t({})
        self.loot.choose(o, a, mem, self.values)
        return dict(mem.why.items())

    def test_room_chests_skipped_except_must_have(self):
        kinds = {1: ('item', 0x07D), 6: ('spell', 0x1A)}
        why = self.choose_why(self.party(), self.chests(self.FLOOR7, kinds))
        for i in (0, 2, 3, 4, 5):
            self.assertEqual(why.get(i), 'treasure_room')
        self.assertNotEqual(why.get(1), 'treasure_room')   # Todesrute im Raum: holen
        self.assertIsNone(why.get(6))                      # ausserhalb: normale Regeln
        self.assertIsNone(why.get(1))

    def test_room_must_have_gone_once_owned(self):
        kinds = {1: ('item', 0x07D)}
        why = self.choose_why(self.party(equipment=(0x092,)), self.chests(self.FLOOR7, kinds))
        self.assertEqual(why.get(1), 'treasure_room')

    def test_switch_off(self):
        self.values.treasure_room = None
        why = self.choose_why(self.party(), self.chests(self.FLOOR7))
        self.assertNotIn('treasure_room', why.values())


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BotGuardTests(unittest.TestCase):
    """[Nutzer]: vermeiden, dass zwei Trupps uns beruehren; Schatzraum-Rechtecke aus dem Hoehlen-Header."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.b = b = synthetic()
        put16(b, 0xBBE, 60)
        for i in range(8, 40):
            b[0x0622+i] = 0xFF
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: b[a]})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        prefix = script.split('state.stair_retries=0', 1)[0]
        cwd = os.getcwd()
        os.chdir(LUA)
        try:
            self.api = self.lua.eval("function(s) return assert(load(s,'main'))() end")(
                prefix+'\nreturn {two=two_groups_at,near=other_group_near,boxes=treasure_boxes,inb=in_boxes,'
                       'state=state,CFG=CFG}')
        finally:
            os.chdir(cwd)

    def enemy(self, slot, x, y, wide=False):
        self.b[0x0622+slot] = 0
        self.b[0x06BA+slot], self.b[0x06E2+slot] = x, y
        self.b[0x1E216+slot] = 2 if wide else 0

    def test_single_group_is_fine(self):
        self.enemy(9, 21, 20)
        self.assertIsNone(self.api.two(20, 20, 3))

    def test_second_group_within_three_blocks(self):
        self.enemy(9, 21, 20)
        self.enemy(12, 20, 23)
        a, b = self.api.two(20, 20, 3)
        self.assertEqual((a.slot, a.d, b.slot, b.d), (9, 1, 12, 3))

    def test_second_group_far_or_first_not_touching(self):
        self.enemy(9, 21, 20)
        self.enemy(12, 20, 24)                  # 4 Felder: ok
        self.assertIsNone(self.api.two(20, 20, 3))
        self.enemy(9, 22, 20)                   # erster 2 Felder: noch kein Kontakt
        self.enemy(12, 20, 22)
        self.assertIsNone(self.api.two(20, 20, 3))

    def test_wide_enemy_second_tile_counts(self):
        self.enemy(9, 21, 20)
        self.enemy(12, 15, 21, wide=True)       # zweites Feld (16,21) -> Abstand 5; erstes 6
        self.assertIsNone(self.api.two(20, 20, 3))
        self.enemy(12, 16, 20, wide=True)       # zweites Feld (17,20) -> Abstand 3
        self.assertEqual(self.api.two(20, 20, 3)[1].slot, 12)

    def test_other_group_near_skips_target(self):
        self.enemy(9, 21, 20)
        self.assertIsNone(self.api.near(9, 21, 20, 3))
        self.enemy(14, 23, 21)
        self.assertEqual(self.api.near(9, 21, 20, 3), 14)

    def test_boxes_from_header(self):
        loot = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_loot.lua').read_text(encoding='utf-8'))
        values = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_loot_values.lua').read_text(encoding='utf-8'))
        self.api.state.treasure_rooms_fn = self.lua.eval(
            'function(l,v) return function(c) return l.treasure_rooms(c,v.treasure_room) end end')(loot, values)
        pts = TreasureRoomTests.FLOOR7
        self.b[0x1E734] = len(pts)
        for i, (x, y) in enumerate(pts):
            self.b[0x1E736+i], self.b[0x1E73E+i] = x, y
        boxes = self.api.boxes()
        self.assertEqual(len(boxes), 1)
        self.assertTrue(self.api.inb(boxes, 15, 30))
        self.assertFalse(self.api.inb(boxes, 29, 30))
        self.api.CFG.TREASURE_ROOM_AVOID = False
        self.assertEqual(len(self.api.boxes()), 0)


if __name__ == '__main__':
    unittest.main()
