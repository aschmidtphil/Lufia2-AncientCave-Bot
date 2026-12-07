"""05.12.: Gegner-Skript-VM (lufia_enemy_vm.lua) - nur selbstgebaute Skripte, keine ROM-Daten."""
import unittest

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EnemyVmTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_enemy_vm.lua').read_text(encoding='utf-8'))
        self.attr = {}
        self.cls = {}
        self.dark = set()
        self.height = {}

    def t(self, d):
        return self.lua.table_from(d)

    def world(self, prog, enemies, maxim=(10, 10, 0), rng=None, idx=0, size=40):
        attr, cls, dark, height = self.attr, self.cls, self.dark, self.height

        def a(x, y):
            if x < 0 or y < 0 or x >= size or y >= size:
                return None
            return attr.get((x, y), 0)
        mp = self.t({'attr': a, 'class': lambda x, y: cls.get((x, y), 0),
                     'dark': lambda x, y: (x, y) in dark, 'height': lambda x, y: height.get((x, y), 0)})
        ens = []
        for e in enemies:
            e = dict(e)
            e['box'] = self.t(e.get('box', [0, 0, 255, 255]))
            if 'sa' in e:
                e['sa'] = self.t(e['sa'])
            ens.append(self.t(e))
        table = rng or {k: 0 for k in range(55)}
        return self.m.new_world(self.t({'map': mp, 'rb': lambda o: prog.get(o, 0x17), 'rng': self.t(table),
                                        'rng_idx': idx, 'maxim': self.t(dict(zip('xyf', maxim))),
                                        'enemies': self.t(ens)}))

    def step(self, w, kind='B', x=None, y=None, f=None, held=0):
        m = w.maxim
        return self.m.simulate(w, self.t({'kind': kind, 'x': m.x if x is None else x, 'y': m.y if y is None else y,
                                          'f': m.f if f is None else f, 'held': held}))

    @staticmethod
    def en(slot, x, y, cur=0, f=0, **kw):
        d = {'slot': slot, 'x': x, 'y': y, 'f': f, 'cur': cur, 'timer': 0, 'flags': 0}
        d.update(kw)
        return d

    # ---------- Zufall ----------
    def test_refill_and_fork_share_table(self):
        t = {k: (k*37+11) % 256 for k in range(55)}
        c = [t[k] for k in range(55)]
        for i in range(24):
            c[i] ^= c[i+31]
        for i in range(24, 55):
            c[i] ^= c[i-24]
        out = self.m.rng_refill(self.t(t))
        self.assertEqual([out[k] for k in range(55)], c)
        g = self.m.rng_new(self.t(t), 53)
        h = self.m.rng_fork(g)
        self.assertEqual(self.m.rng_next(g), t[54])
        self.assertEqual(self.m.rng_next(g), c[0])          # Neufuellung
        self.assertEqual(self.m.rng_next(h), t[54])         # Kopie unabhaengig
        self.assertEqual(self.m.rng_scale(h, 4), (4*c[0])//256)

    # ---------- Schrittregel ----------
    def test_step_rule_box_class_attribute(self):
        w = self.world({}, [self.en(8, 5, 5, box=[5, 5, 10, 10])])
        e = w.list[1]
        self.assertEqual(self.m.step_check(w, e, 0), (False, 'kasten'))       # hoch: y-1 < min_y
        self.assertTrue(self.m.step_check(w, e, 1))
        self.cls[(6, 5)] = 3                                                     # Tuer/Eingang
        self.assertEqual(self.m.step_check(w, e, 3), (False, 'feldart'))
        self.cls[(6, 5)] = 7
        self.attr[(6, 5)] = 0x20                                                 # rechts: Ziel&AB
        self.assertEqual(self.m.step_check(w, e, 3), (False, 'attribut'))
        self.attr[(6, 5)] = 0x44                                                 # 04/40 sperren nicht
        self.assertTrue(self.m.step_check(w, e, 3))
        self.attr[(5, 5)] = 0x10                                                 # hoch: eigenes&10
        self.assertTrue(self.m.attr_blocked(w, 5, 5, 4, False))
        self.assertFalse(self.m.attr_blocked(w, 5, 5, 0, False))

    def test_wide_enemy_checks_second_column(self):
        self.attr[(9, 7)] = 0x01
        w = self.world({}, [self.en(8, 7, 7, size=3)])
        self.assertTrue(self.m.attr_blocked(w, 7, 7, 6, True))                  # rechts: Feld x+2
        self.assertFalse(self.m.attr_blocked(w, 7, 7, 6, False))
        self.attr[(8, 8)] = 0x01
        self.assertTrue(self.m.attr_blocked(w, 7, 7, 0, True))                  # runter: Spalte x+1

    # ---------- Ablauf je Aktion ----------
    def test_slot_order_timer_gate_and_sleep(self):
        # 0: 16 (Zufallsschritt) | 1: 09 00 02 | 4: 22 00 00
        prog = {0: 0x16, 1: 0x09, 2: 0x00, 3: 0x02, 4: 0x22, 5: 0x00, 6: 0x00}
        rng = {k: 0 for k in range(55)}
        rng[1], rng[2] = 0xC0, 0x40                       # Bytes nach Zeiger 0: rechts, runter
        w = self.world(prog, [self.en(9, 5, 5), self.en(8, 15, 5), self.en(10, 20, 5, timer=2),
                              self.en(11, 25, 5, flags=0x40)], rng=rng)
        res = self.step(w)
        e8, e9, e10, e11 = (self.m.find(w, s) for s in (8, 9, 10, 11))
        self.assertEqual((e8.x, e8.y, e8.f), (16, 5, 6))   # Platz 8 zuerst: 1. Byte
        self.assertEqual((e9.x, e9.y, e9.f), (5, 6, 0))    # Platz 9: 2. Byte
        self.assertEqual((e10.timer, e10.cur), (1, 0))     # Zeitgeber 2 -> 1, kein Lauf
        self.assertTrue(res[11].sleep)                     # schlaeft: nichts
        self.assertEqual(w.g.n, 2)
        res = self.step(w, kind='turn', f=2)               # Drehen: keine Zug-Marke
        self.assertEqual((e10.timer, w.g.n), (1, 2))

    def test_dark_cell_sets_sleep_flag(self):
        prog = {0: 0x30, 1: 0x02, 2: 0x22, 3: 0x00, 4: 0x00}
        self.dark.add((5, 5))
        w = self.world(prog, [self.en(8, 5, 5)])
        self.step(w)
        e = w.list[1]
        self.assertEqual((e.cur, e.flags & 0x40, e.x), (0, 0x40, 5))
        self.dark.clear()
        self.step(w)                                       # Flag bleibt -> schlaeft weiter
        self.assertEqual((e.cur, e.x), (0, 5))

    def test_blocked_step_turns_only_on_attribute(self):
        prog = {0: 0x03, 1: 0x22, 2: 0x00, 3: 0x00}
        self.attr[(6, 5)] = 0x80
        w = self.world(prog, [self.en(8, 5, 5, f=0)])
        self.step(w)
        e = w.list[1]
        self.assertEqual((e.x, e.f), (5, 6))               # Attribut: Blick dreht
        self.attr[(6, 5)] = 0
        self.cls[(6, 5)] = 2
        e.f = 0
        self.step(w)
        self.assertEqual((e.x, e.f), (5, 0))               # Feldart: Blick bleibt

    def test_chase_toggle_alternates_axes(self):
        prog = {0: 0x10, 1: 0x22, 2: 0x00, 3: 0x00}
        w = self.world(prog, [self.en(8, 5, 5, rec0=0)], maxim=(8, 9, 0))
        e = w.list[1]
        self.step(w)
        self.assertEqual((e.x, e.y, e.rec0), (6, 5, 0xFF))  # waagrecht zuerst, dann FF
        self.step(w)
        self.assertEqual((e.x, e.y, e.rec0), (6, 6, 0))     # senkrecht zuerst, dann 0
        self.step(w)
        self.assertEqual((e.x, e.y), (7, 6))

    def test_radius_and_interval_are_8bit_exact(self):
        self.assertTrue(self.m.near8(10, 12, 2))
        self.assertFalse(self.m.near8(10, 13, 2))
        self.assertFalse(self.m.near8(1, 200, 3))            # lo laeuft unter 0 -> fern
        self.assertTrue(self.m.interval8(10, 1, 11))
        self.assertFalse(self.m.interval8(10, 1, 12))
        # 31 03 -> fern: Sprung nach 8 (Halt 17), nah: weiter mit 10
        prog = {0: 0x31, 1: 0x03, 2: 0x08, 3: 0x00, 4: 0x10, 5: 0x22, 6: 0x00, 7: 0x00, 8: 0x17}
        w = self.world(prog, [self.en(8, 5, 5), self.en(9, 30, 30)], maxim=(8, 5, 0))
        self.step(w)
        self.assertEqual((self.m.find(w, 8).x, self.m.find(w, 9).cur), (6, 8))

    def test_free_run_gives_double_step(self):
        # Goldgolem-Art: 0C 10 | 1A 01 | 34 | 09 00 00 | 34 | 09 00 01 | 0C 08 | 22 00 00
        prog = {0: 0x0C, 1: 0x10, 2: 0x1A, 3: 0x01, 4: 0x34, 5: 0x09, 6: 0x00, 7: 0x00, 8: 0x34,
                9: 0x09, 10: 0x00, 11: 0x01, 12: 0x0C, 13: 0x08, 14: 0x22, 15: 0x00, 16: 0x00}
        w = self.world(prog, [self.en(8, 5, 5), self.en(9, 20, 20, cur=0x20)], maxim=(10, 5, 0))
        res = self.step(w)
        e = w.list[1]
        self.assertEqual((e.x, e.cur, e.timer, e.free, res[8].free), (7, 12, 1, 0, 1))
        self.assertEqual(w.g.n, 2)

    def test_mirror_and_opposite_follow_held_direction(self):
        prog = {0: 0x3E, 1: 0x22, 2: 0x00, 3: 0x00, 0x10: 0x15, 0x11: 0x22, 0x12: 0x10, 0x13: 0x00}
        w = self.world(prog, [self.en(8, 5, 5), self.en(9, 20, 20, cur=0x10)], maxim=(10, 10, 6))
        self.step(w, kind='step', x=11, y=10, f=6, held=1)  # Maxim rechts
        self.assertEqual((w.list[1].x, w.list[1].y), (5, 6))   # 3E: rechts -> runter
        self.assertEqual((w.list[2].x, w.list[2].y), (19, 20))  # 15: rechts -> links
        self.step(w, held=0)                                   # Schlag: nichts gedrueckt
        self.assertEqual((w.list[1].x, w.list[1].y), (5, 6))

    def test_wall_follower_with_records(self):
        # wie ein Hindernislaeufer: R0 = Richtung; frei -> Schritt, gesperrt -> drehen
        # 0: 20 00 02 00 -> 0x10 | 6: 20 00 02 01 -> 0x20 | 0C: 22 00 00
        # 10: 46 06 -> 0x18 | 14: 03 | 15: 22 00 00 | 18: 25 00 01 | 1B: 22 00 00
        # 20: 46 00 -> 0x28 | 24: 01 | 25: 22 00 00 | 28: 25 00 00 | 2B: 22 00 00
        prog = {0: 0x20, 1: 0, 2: 2, 3: 0, 4: 0x10, 5: 0, 6: 0x20, 7: 0, 8: 2, 9: 1, 10: 0x20, 11: 0,
                12: 0x22, 13: 0, 14: 0,
                0x10: 0x46, 0x11: 6, 0x12: 0x18, 0x13: 0, 0x14: 0x03, 0x15: 0x22, 0x16: 0, 0x17: 0,
                0x18: 0x25, 0x19: 0, 0x1A: 1, 0x1B: 0x22, 0x1C: 0, 0x1D: 0,
                0x20: 0x46, 0x21: 0, 0x22: 0x28, 0x23: 0, 0x24: 0x01, 0x25: 0x22, 0x26: 0, 0x27: 0,
                0x28: 0x25, 0x29: 0, 0x2A: 0, 0x2B: 0x22, 0x2C: 0, 0x2D: 0}
        self.attr[(8, 5)] = 0x80                            # Wand rechts von 7,5
        w = self.world(prog, [self.en(8, 5, 5, rec0=0)], maxim=(30, 30, 0))
        e = w.list[1]
        self.step(w)
        self.step(w)
        self.assertEqual((e.x, e.y), (7, 5))
        self.step(w)                                        # rechts gesperrt -> R0=1, sofort runter
        self.assertEqual((e.x, e.y, e.rec0), (7, 6, 1))
        self.assertEqual(w.g.n, 0)

    def test_teleport_vanish_appear(self):
        # 43 (Ziel um sich) | 42 | 09 00 00 | 40 | 16 | 09 00 05 | 17
        prog = {0: 0x43, 1: 0x42, 2: 0x09, 3: 0x00, 4: 0x00, 5: 0x40, 6: 0x16, 7: 0x09, 8: 0x00, 9: 0x05, 10: 0x17}
        rng = {k: 0 for k in range(55)}
        rng[1], rng[2], rng[3], rng[4] = 0x80, 0x00, 0x00, 0x80   # Achse 0: oben, Weite 2 | Achse 2: links, Weite 2+..
        w = self.world(prog, [self.en(8, 10, 10, box=[0, 0, 30, 30])], maxim=(1, 1, 0), rng=rng)
        res = self.step(w)
        e = w.list[1]
        self.assertTrue(res[8].gone)
        self.assertEqual((e.x, e.y), (0, 0))
        dest = (e.sa.x, e.sa.y)
        self.assertEqual(dest[1], 8)                        # zwei nach oben
        self.assertLess(dest[0], 10)                        # nach links
        res = self.step(w)
        self.assertTrue(res[8].appear)
        self.assertEqual((e.x, e.y), dest)                  # Schritt nach Erscheinen (16) bei 0,0 abgelehnt
        self.assertTrue(self.m.cell(w, dest[0], dest[1]) & 1)   # belegt erst nach der Aktion

    def test_behind_maxim_teleport_target(self):
        prog = {0: 0x3F, 1: 0x02, 2: 0x10, 3: 0x00, 4: 0x40, 5: 0x17, 0x10: 0x17}
        w = self.world(prog, [self.en(8, 3, 3)], maxim=(10, 10, 6))   # Maxim schaut rechts
        self.step(w)
        e = w.list[1]
        self.assertEqual((e.x, e.y), (8, 10))               # 2 Felder links hinter ihm
        self.attr[(9, 10)] = 0x80
        w = self.world(prog, [self.en(8, 3, 3)], maxim=(10, 10, 6))
        self.step(w)
        self.assertEqual((w.list[1].cur, w.list[1].x), (0x10, 3))    # Lauf zu kurz -> Sprung

    def test_unknown_opcode_makes_later_random_users_unsure(self):
        prog = {0: 0x29, 0x10: 0x16, 0x11: 0x22, 0x12: 0x10, 0x13: 0x00, 0x20: 0x03, 0x21: 0x22, 0x22: 0x20, 0x23: 0}
        w = self.world(prog, [self.en(8, 5, 5), self.en(9, 15, 15, cur=0x10), self.en(10, 25, 25, cur=0x20)])
        self.step(w)
        self.assertEqual(w.list[1].unsure, 'Befehl 29')
        self.assertEqual(w.list[2].unsure, 'Zufall')
        self.assertIsNone(w.list[3].unsure)                 # fester Schritt bleibt sicher
        self.assertEqual(w.unknown['Befehl 29'], 1)

    def test_occupancy_order_and_maxim_first(self):
        # beide wollen nach rechts; Platz 8 steht links von Platz 9: 9 zieht zuerst nicht (Platz 8 zuerst -> blockiert)
        prog = {0: 0x03, 1: 0x22, 2: 0x00, 3: 0x00}
        self.attr[(5, 5)] = 1
        self.attr[(6, 5)] = 1
        w = self.world(prog, [self.en(8, 5, 5), self.en(9, 6, 5)], maxim=(20, 20, 0))
        self.step(w)
        self.assertEqual((w.list[1].x, w.list[2].x), (5, 7))
        self.step(w)
        self.assertEqual((w.list[1].x, w.list[2].x), (6, 8))  # frei gewordenes Feld genutzt
        # Maxim zieht zuerst: sein altes Feld ist frei
        self.attr.clear()
        self.attr[(10, 10)] = 1
        w = self.world({0: 0x02, 1: 0x17}, [self.en(8, 11, 10)], maxim=(10, 10, 4))
        self.step(w, kind='step', x=10, y=9, f=4, held=8)
        self.assertEqual(w.list[1].x, 10)

    def test_forecast_stops_on_contact_with_class(self):
        prog = {0: 0x10, 1: 0x22, 2: 0x00, 3: 0x00}
        w = self.world(prog, [self.en(8, 5, 10, f=0, rec0=0)], maxim=(9, 10, 2))
        steps = self.m.steps_from_actions(9, 10, 2, self.t(['B', 'B', 'B', 'B']), None)
        frames, _ = self.m.forecast(w, steps)
        self.assertEqual(len(frames), 3)                    # 6,10 -> 7,10 -> 8,10 Kontakt
        c = frames[3].contacts[1]
        self.assertEqual((c.slot, c.cls), (8, 'normal'))    # beide schauen sich an
        self.assertEqual(w.list[1].x, 5)                    # Original unveraendert
        self.assertEqual(self.m.contact_class(2, 9, 10, 2, 8, 10), '7F')   # Maxim sieht seinen Ruecken
        self.assertEqual(self.m.contact_class(6, 9, 10, 6, 8, 10), '80')   # er sieht Maxims Ruecken

    # ---------- Planung (05.12.) ----------
    def plan(self, w, **opts):
        o = {'dist': lambda x, y: abs(20-x)+abs(10-y)}
        o.update(opts)
        best, by, info = self.m.plan(w, self.t(o))
        return best, by, info

    def test_plan_avoids_standing_enemy_in_the_way(self):
        w = self.world({0: 0x17}, [self.en(8, 12, 10, f=0)], maxim=(10, 10, 6))
        best, by, _ = self.plan(w)
        self.assertEqual(by['Right'].contact, 1)          # Schritt rechts -> neben dem Gegner
        self.assertEqual(best.contact, 0)
        self.assertNotEqual(best.name, 'Right')
        self.assertEqual(w.maxim.x, 10)                   # Welt unveraendert

    def test_plan_first_strike_from_behind(self):
        # Gegner bei 12,10 schaut nach oben; Maxim 10,12: rechts, rechts, hoch = gerader Anlauf in den Ruecken (7F).
        w = self.world({0: 0x17}, [self.en(8, 12, 10, f=4)], maxim=(10, 12, 6))
        best, by, _ = self.plan(w, want=lambda s: s == 8, only_want=True, H=4,
                                accept=self.t({'7F': True}), dist=None)
        self.assertEqual((best.name, best.cls, best.depth, best.want), ('Right', '7F', 3, True))
        # Abbiegen auf den Gegner (rechts, hoch-rechts) waere seitlich: nicht als Erstschlag angenommen
        best, by, _ = self.plan(w, want=lambda s: s == 8, only_want=True, H=2,
                                accept=self.t({'7F': True}), dist=None)
        self.assertIsNone(best)

    def test_plan_prefers_back_contact_over_face_contact(self):
        # Gegner schaut Maxim an: Kontakt von vorn ist kein Erstschlag (Klasse normal)
        w = self.world({0: 0x17}, [self.en(8, 12, 10, f=2)], maxim=(10, 10, 6))
        best, by, _ = self.plan(w, want=lambda s: s == 8, only_want=True, H=1, accept=self.t({'7F': True}), dist=None)
        self.assertIsNone(best)
        best, by, _ = self.plan(w, want=lambda s: s == 8, H=1, dist=None)
        self.assertEqual((by['Right'].cls, by['Right'].want), ('normal', True))

    def test_map_cache_reuses_cells_per_key(self):
        reads = []
        mem = {0x05B9: 4}

        def r(a):
            reads.append(a)
            return mem.get(a, 0)
        key = {'k': 1}
        io = self.t({'r': r, 'map_key': lambda: key['k']})
        self.m.read_map(io)
        n1 = len(reads)
        self.m.read_map(io)
        n2 = len(reads)-n1
        self.assertLess(n2, n1)                            # nur Attribute neu
        key['k'] = 2
        reads.clear()
        self.m.read_map(io)
        self.assertEqual(len(reads), n1)

    def test_read_world_from_io(self):
        mem = {}

        def put(a, v):
            mem[a] = v
        put(0x05B9, 4)
        for k in range(55):
            put(0x0521+k, k)
        put(0x0559, 7)
        put(0x06BA, 1); put(0x06E2, 1); put(0x0692, 6)
        put(0x05AA, 0x00); put(0x05AB, 0x00)
        put(0x1D008, 0x00); put(0x1D009, 0x80)            # Zellbasis 7F:8000
        put(0x1D03E, 0x00); put(0x1D03F, 0x90)            # Feldarttabelle 7F:9000
        # Zelle 2,1: Kachel 5, oberes Byte 0x30|0x40 (dunkel, Hoehe 1)
        i = 1*4+2
        put(0x18000+2*i, 5); put(0x18000+2*i+1, 0x70)
        put(0x19005, 7)
        put(0x4000+i, 0x21)
        slot = 8
        put(0x0622+slot, 0); put(0x06BA+slot, 2); put(0x06E2+slot, 1); put(0x070A+slot, 0x0B)
        put(0x1E506+3*slot, 0xBF); put(0x1E507+3*slot, 0x9B)  # 9AFF + C0
        put(0x1E216+slot, 3); put(0x1291+slot, 0x09)
        for s in range(9, 40):
            put(0x0622+s, 0x80)
        io = self.t({'r': lambda a: mem.get(a, 0), 'rom': lambda o: 0x30})
        w = self.m.read_world(io)
        e = w.list[1]
        self.assertEqual((e.slot, e.cur, e.size, e.free, w.g.idx, w.maxim.f), (8, 0xC0, 3, 1, 7, 6))
        self.assertEqual(w.map['class'](2, 1), 7)
        self.assertTrue(w.map.dark(2, 1))
        self.assertEqual(w.map.height(2, 1), 1)
        self.assertEqual(w.map.attr(2, 1), 0x21)
        self.assertIsNone(w.map.attr(4, 1))
        self.assertTrue(self.m.rom_ok(io))
        self.assertEqual(len(list(w.list.values())), 1)


if __name__ == '__main__':
    unittest.main()
