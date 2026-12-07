"""04.12.: Gegnervorhersage-Testskript - reine Hilfsfunktionen (ohne BizHawk)."""
import unittest

from test_live_monitor import LUA, LuaRuntime


@unittest.skipUnless(LuaRuntime, 'lupa required')
class GegnerVorhersageTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_gegner_vorhersage.lua').read_text(encoding='utf-8'))

    def table(self, d):
        return self.lua.table_from(d)

    def test_refill_matches_python(self):
        t = [(k*37+11) % 256 for k in range(55)]
        c = list(t)
        for i in range(24):
            c[i] ^= c[i+31]
        for i in range(24, 55):
            c[i] ^= c[i-24]
        out = self.m.rng_refill(self.table(dict(enumerate(t))))
        self.assertEqual([out[k] for k in range(55)], c)

    def test_rng_used_with_wrap(self):
        self.assertEqual(self.m.rng_used(10, 13), (3, False))
        self.assertEqual(self.m.rng_used(53, 2), (4, True))   # 54, Neufuellung->0, 1, 2

    def test_track_and_compare(self):
        e = lambda x, y, f: self.table({'x': x, 'y': y, 'f': f})
        self.assertEqual(self.m.track(e(5, 5, 0), e(6, 5, 6)), 'R')
        self.assertEqual(self.m.track(e(5, 5, 0), e(5, 5, 2)), 't')
        self.assertEqual(self.m.track(e(5, 5, 0), None), 'x')
        ok, n, diffs = self.m.compare(self.table({8: e(5, 5, 0)}), self.table({8: e(5, 6, 0)}))
        self.assertFalse(ok)
        self.assertEqual(n, 1)
        self.assertEqual(diffs[1].slot, 8)
        ok, _, _ = self.m.compare(self.table({8: e(5, 5, 0)}), self.table({8: e(5, 5, 0)}))
        self.assertTrue(ok)

    def test_describe_first_change(self):
        e = lambda x, y, f: self.table({'x': x, 'y': y, 'f': f})
        fr = lambda en, battle=False: self.table({'enemies': self.table(en), 'battle': battle})
        frames = self.table({0: fr({8: e(5, 5, 0)}), 1: fr({8: e(5, 5, 0)}), 2: fr({8: e(6, 5, 6)}),
                             3: fr({8: e(6, 5, 6)})})
        txt, spur = self.m.describe(8, frames, 4)
        self.assertEqual(txt, '+2: Schritt rechts nach 6,5')
        self.assertEqual(spur, '. R .')
        frames = self.table({0: fr({8: e(5, 5, 0)}), 1: fr({8: e(5, 5, 0)})})
        txt, _ = self.m.describe(8, frames, 4)
        self.assertEqual(txt, 'bewegt sich in den naechsten 1 Aktionen nicht')

    def test_model_outcomes_and_eval(self):
        o = lambda x, y, f, p: self.table({'x': x, 'y': y, 'face': f, 'p': p})
        outs = self.m.outcomes(self.table({1: o(5, 5, 0, 0.3), 2: o(6, 5, 6, 0.6), 3: o(5, 5, 0, 0.1)}))
        self.assertEqual((outs[1].x, round(outs[1].p, 2)), (6, 0.6))
        self.assertEqual(round(outs[2].p, 2), 0.4)                 # gleiche Lage zusammengefasst
        ist = self.table({'x': 6, 'y': 5, 'f': 6})
        ev = self.m.eval_model(outs, ist)
        self.assertTrue(ev.right)
        self.assertFalse(ev.sure)                                   # 60 % < 95 %
        ev = self.m.eval_model(self.m.outcomes(self.table({1: o(5, 5, 0, 1.0)})), ist)
        self.assertTrue(ev.sure)
        self.assertFalse(ev.right)                                  # sicher und FALSCH
        self.assertEqual(ev.p_ist, 0)
        e = self.table({'x': 5, 'y': 5, 'f': 0})
        self.assertEqual(self.m.outcome_text(e, outs[1]), 'geht 1 Feld nach rechts (auf 6,5)')


    def test_summary_random_direction(self):
        o = lambda x, y, f, p: self.table({'x': x, 'y': y, 'face': f, 'p': p})
        e = self.table({'x': 5, 'y': 5, 'f': 0})
        outs = self.m.outcomes(self.table({1: o(5, 6, 0, 0.225), 2: o(4, 5, 2, 0.225), 3: o(5, 4, 4, 0.225),
                                           4: o(6, 5, 6, 0.225), 5: o(5, 5, 0, 0.1)}))
        self.assertEqual(self.m.summary(outs, e).kind, 'move_unknown')
        outs = self.m.outcomes(self.table({1: o(5, 5, 0, 0.95), 2: o(6, 5, 6, 0.05)}))
        sm = self.m.summary(outs, e)
        self.assertEqual((sm.kind, sm.text), ('stay', 'keine Bewegung (bleibt stehen)'))
        self.assertEqual(self.m.where(-3, 3), 'unten links')
        self.assertEqual(self.m.where(1, -3), 'oben')


    def test_rng_direction_0B_real_round(self):
        # 04.12. [DE Lauf 201239, Runde 2 (Schlag)]: Zeiger 52, Moskito (Platz 9) zog rechts, Blob (12) links.
        hexs = ('BB9B5968E09F1A3983E77B8216518A8970F59D4423DDE70951030252031969EB9A31852463F70BB95517BFBF67A3FC2BD7940D00CACAAF')
        t = self.table(dict(enumerate(bytes.fromhex(hexs))))
        e = lambda pat, timer: self.table({'pat': pat, 'timer': timer})
        lst = self.table({8: e(0x1E, 0), 9: e(0x0B, 1), 12: e(0x0B, 1)})
        d = self.m.rng_dirs_0B(lst, t, 52, None)
        self.assertEqual((d[9], d[12]), (6, 2))           # rechts, links
        lst = self.table({9: e(0x0B, 2), 12: e(0x0B, 2)})  # Zeitgeber != 1: zieht nicht
        self.assertEqual(len(list(self.m.rng_dirs_0B(lst, t, 52, None).items())), 0)

    def test_rng_direction_0B_timer0_consumes_first(self):
        # 04.12. [DE Lauf 203418, Aktion 9]: Moskito (9) Zeitgeber 0 zieht Byte 1, Blob (12) zieht Byte 2 -> runter.
        hexs = ('263F8F9C7FB18623816AF32197EA905AD83CCB7B934F72BAEE6BDA932AC1B1454931DB1185F31C45D657486BD3EC5FB4780A6998684D05')
        t = self.table(dict(enumerate(bytes.fromhex(hexs))))
        e = lambda pat, timer: self.table({'pat': pat, 'timer': timer})
        lst = self.table({8: e(0x1E, 0), 9: e(0x0B, 0), 12: e(0x0B, 1)})
        d = self.m.rng_dirs_0B(lst, t, 50, None)
        self.assertEqual(dict(d.items()), {12: 0})        # nur Blob bewegt sich, nach unten

    def test_rng_plan_beetle_0F_real(self):
        # 04.12. [DE Lauf 204939]: Kaefer (21, Muster 0F) vor Blob (24, 0B) in Platzreihenfolge.
        e = lambda x, y, f, pat, timer: self.table({'x': x, 'y': y, 'f': f, 'pat': pat, 'timer': timer})
        # Aktion 65: Kaefer Byte 111 >= 64 -> bleibt, zieht 2 Bytes; Blob nimmt das 3. (47) -> hoch.
        t = self.table(dict(enumerate(bytes.fromhex(
            'CDCB87182182A0FCD7DF522F834C9382F6E0A3A92F3DE4A3075E6818DF56DE577536C78F8F4372D8F9A5296498F10A1A2BE5326F832F78'))))
        lst = self.table({21: e(18, 28, 2, 0x0F, 0), 24: e(16, 27, 6, 0x0B, 1)})
        plan = self.m.rng_plan(lst, t, 50, None, 18, 32)
        self.assertTrue(plan[21].stay)
        self.assertEqual(plan[24].face, 4)
        # Aktion 84: Kaefer Byte 56 < 64, Blick runter -> waagrecht auf Maxim (21,32) zu = rechts; Blob 2. Byte -> hoch.
        t = self.table(dict(enumerate(bytes.fromhex(
            '43C4A1EF2765749E5F339969180C2D492D7D4370E84CBF9EDE247828563E49472523A9E0709B3D1938132C8F30037E5F68219380A44A0C'))))
        lst = self.table({21: e(18, 31, 0, 0x0F, 1), 24: e(16, 30, 0, 0x0B, 1)})
        plan = self.m.rng_plan(lst, t, 39, None, 21, 32)
        self.assertEqual((plan[21].face, plan[24].face), (6, 4))

    def test_blocked_step_ignores_facing(self):
        outs = self.m.outcomes(self.table({1: self.table({'x': 5, 'y': 5, 'face': 0, 'anyf': True, 'p': 1})}))
        ev = self.m.eval_model(outs, self.table({'x': 5, 'y': 5, 'f': 6}))
        self.assertTrue(ev.right and ev.sure)

    def test_vm_runs_scripts_in_slot_order(self):
        # 04.12. Selbstgebautes Skript (keine ROM-Daten): 30 | 28 80 -> 0A | 10 | 22 00 | (0A:) 09 00 02 | 22 00.
        prog = {0: 0x30, 1: 0x28, 2: 0x80, 3: 0x0A, 4: 0x00, 5: 0x10, 6: 0x22, 7: 0x00, 8: 0x00,
                0x0A: 0x09, 0x0B: 0x00, 0x0C: 0x02, 0x0D: 0x22, 0x0E: 0x00, 0x0F: 0x00,
                0x20: 0x30, 0x21: 0x16, 0x22: 0x22, 0x23: 0x20, 0x24: 0x00}
        ctx = self.table({'rb': lambda o: prog[o], 'mx': 5, 'my': 5, 'pass': lambda *a: True})
        t = self.table({k: 0 for k in range(55)})
        t[1], t[2], t[3] = 0x10, 0xC0, 0x90          # Bytes nach Zeiger 0
        e = lambda cur, timer, flags=0: self.table({'cur': cur, 'timer': timer, 'x': 1, 'y': 1, 'f': 0, 'flags': flags})
        lst = self.table({8: e(0, 0), 9: e(0x20, 1), 10: e(0x20, 2), 11: e(0x20, 0, 0x40)})
        plan = self.m.vm_plan(lst, t, 0, ctx)
        self.assertEqual(plan[8].kind, 'zu')                 # 0x10 < 0x80 -> Schritt zu Maxim
        self.assertEqual((plan[9].kind, plan[9].face), ('step', 6))   # 2. Byte 0xC0*4/256 = 3 -> rechts
        self.assertEqual((plan[10].kind, plan[10].timer), ('wartet', 1))
        self.assertEqual(plan[11].kind, 'ruht')
        self.assertEqual(plan.bytes, 2)

    def test_vm_rotate_ahead_and_fast_steps(self):
        # 04.12. Selbstgebautes Skript (keine ROM-Daten) nach [US-Decomp CD32/CD4F/C8EE]:
        # 0: 3D 10 00 (Maxim vor mir -> 10) | 3: 3C (drehen) | 4: 22 00 00
        # 10: 0C 10 (Tempo 16) | 12: 1A 01 | 14: 10 | 15: 10 | 16: 0C 08 | 18: 22 00 00
        prog = {0: 0x3D, 1: 0x10, 2: 0x00, 3: 0x3C, 4: 0x22, 5: 0x00, 6: 0x00,
                0x10: 0x0C, 0x11: 0x10, 0x12: 0x1A, 0x13: 0x01, 0x14: 0x10, 0x15: 0x10,
                0x16: 0x0C, 0x17: 0x08, 0x18: 0x22, 0x19: 0x00, 0x1A: 0x00}
        t = self.table({k: 0 for k in range(55)})
        e = lambda f: self.table({'cur': 0, 'timer': 0, 'x': 5, 'y': 5, 'f': f, 'flags': 0})
        ctx = self.table({'rb': lambda o: prog[o], 'mx': 5, 'my': 2, 'pass': lambda *a: True})
        plan = self.m.vm_plan(self.table({8: e(0)}), t, 0, ctx)     # Blick runter, Maxim oben
        self.assertEqual((plan[8].kind, plan[8].face, plan[8].cur), ('dreht', 2, 4))
        plan = self.m.vm_plan(self.table({8: e(4)}), t, 0, ctx)     # Blick hoch: Maxim vor ihm
        self.assertEqual(plan[8].kind, 'zu')
        self.assertEqual(plan[8].second.kind, 'zu')                 # Tempo 16: zweiter Lauf
        self.assertEqual(plan[8].cur, 0x16)
        self.assertEqual(plan.bytes, 0)

    def test_vm_dormant_cell_stops_script(self):
        # 04.12. [US-Decomp CBB7]: Befehl 30 auf Schlaf-Feld -> ruht, Zeiger bleibt; sonst weiter.
        prog = {0: 0x30, 1: 0x02, 2: 0x22, 3: 0x00, 4: 0x00}
        t = self.table({k: 0 for k in range(55)})
        e = self.table({8: self.table({'cur': 0, 'timer': 0, 'x': 5, 'y': 5, 'f': 0, 'flags': 0})})
        ctx = self.table({'rb': lambda o: prog[o], 'mx': 1, 'my': 1, 'pass': lambda *a: True,
                          'dormant': lambda x, y: (x, y) == (5, 5)})
        plan = self.m.vm_plan(e, t, 0, ctx)
        self.assertEqual((plan[8].kind, plan[8].cur), ('ruht', 0))
        ctx.dormant = lambda x, y: False
        plan = self.m.vm_plan(e, t, 0, ctx)
        self.assertEqual((plan[8].kind, plan[8].face, plan[8].cur), ('step', 2, 2))

    def test_chase_face_uses_toggle(self):
        e = self.table({'x': 3, 'y': 3, 'f': 0, 'claim': 0})
        self.assertEqual(self.m.chase_face(e, 6, 7), 6)       # waagrecht zuerst
        e = self.table({'x': 3, 'y': 3, 'f': 0, 'claim': 255})
        self.assertEqual(self.m.chase_face(e, 6, 7), 0)       # senkrecht zuerst
        self.assertEqual(self.m.chase_face(e, 6, 3), 6)       # gleiche Hoehe -> andere Achse

    def test_enemy_step_rule_like_game(self):
        # 04.12. [US-Decomp D350/D8AB..D913]: Feldart 0/1/7, Attributmasken je Richtung, Kasten.
        cells = {}
        meta = {}
        cell = lambda x, y: cells.get((x, y), 0)
        art = lambda x, y: meta.get((x, y), 0)
        ok = lambda *a: self.m.enemy_step_ok(cell, art, *a)
        self.assertTrue(ok(5, 5, 5, 6, 1, None, False))
        cells[(5, 6)] = 0x44                      # Bits 04/40 sperren Gegner nicht
        self.assertTrue(ok(5, 5, 5, 6, 1, None, False))
        cells[(5, 6)] = 0x10                      # runter: Ziel&9B
        self.assertFalse(ok(5, 5, 5, 6, 1, None, False))
        cells[(5, 5)] = 0x10                      # hoch: eigenes Feld&10
        self.assertFalse(ok(5, 5, 5, 4, 1, None, False))
        cells[(5, 5)] = 0x20                      # links: eigenes&20, rechts: Ziel&AB
        self.assertFalse(ok(5, 5, 4, 5, 1, None, False))
        cells[(5, 5)] = 0
        cells[(6, 5)] = 0x20
        self.assertFalse(ok(5, 5, 6, 5, 1, None, False))
        self.assertTrue(ok(4, 5, 5, 5, 1, None, False))
        meta[(5, 4)] = 3                          # Tuer/Eingang: Schritt nein, Teleport-Lauf ja
        self.assertFalse(ok(5, 5, 5, 4, 1, None, False))
        self.assertTrue(ok(5, 5, 5, 4, 1, None, True))
        meta[(5, 4)] = 7
        self.assertTrue(ok(5, 5, 5, 4, 1, None, False))
        box = self.table([5, 5, 10, 10])          # Kasten min 5/5, max 10/10
        self.assertFalse(ok(5, 5, 5, 4, 1, box, False))
        self.assertFalse(ok(9, 7, 10, 7, 1, box, False))
        self.assertTrue(ok(7, 7, 8, 7, 1, box, False))
        cells[(9, 7)] = 0x01                      # 2 breit: rechts zaehlt Feld x+2
        self.assertFalse(ok(7, 7, 8, 7, 2, None, False))
        self.assertTrue(ok(7, 7, 8, 7, 1, None, False))

    def test_extra_ticks(self):
        e = lambda cur, timer, flags=0: self.table({'cur': cur, 'timer': timer, 'flags': flags})
        before = self.table({8: e(0x244, 2), 9: e(0x340, 0)})
        self.assertFalse(self.m.extra_ticks(before, self.table({8: e(0x244, 1), 9: e(0x341, 0)}), 1))
        self.assertTrue(self.m.extra_ticks(before, self.table({8: e(0x249, 1), 9: e(0x342, 0)}), 1))
        self.assertTrue(self.m.extra_ticks(before, self.table({8: e(0x244, 1), 9: e(0x340, 0)}), 0))
        # 05.12.: gar kein Durchlauf (Schlag ohne Gegnerzug) wird getrennt gemeldet
        self.assertEqual(self.m.extra_ticks(before, self.table({8: e(0x244, 2), 9: e(0x340, 0)}), 1), 'keine')
        self.assertEqual(self.m.extra_ticks(before, self.table({8: e(0x249, 1), 9: e(0x340, 0)}), 1), 'mehr')


if __name__ == '__main__':
    unittest.main()
