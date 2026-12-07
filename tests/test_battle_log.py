"""19.11.: Kampf-Recorder (Aktionsfenster, Flaechenangriffe) und Gefahrengedaechtnis."""
import unittest

from test_live_monitor import LUA, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BattleLogTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_battle_log.lua').read_text(encoding='utf-8'))
        b = synthetic()
        b[0xA7A] = 4
        self.ids = [0, 5, 2, 3]
        for i, cid in enumerate(self.ids):
            p = 0xBAD + cid*0xBE
            b[0xA7B+i] = cid
            put16(b, 0xA80+2*i, p)
            put16(b, p+0x11, 100)
            put16(b, p+0x25, 100)
            b[p+0x0F] = 0
        # zwei Gegner der Art 113
        for slot, ptr in [(0, 0x1500), (1, 0x15C0)]:
            put16(b, 0xA6E+2*slot, ptr)
            b[ptr+0x50] = 113
            put16(b, ptr+0x11, 80)
            put16(b, ptr+0x25, 80)
        self.b = b
        self.now = 0
        self.files = {}
        self.events = []

        class F:
            def __init__(s, store, name, mode):
                s.store, s.name, s.mode, s.buf = store, name, mode, ''
            def read(s, _):
                return s.store.get(s.name, '')
            def write(s, t):
                s.buf += t
            def close(s):
                if 'w' in s.mode:
                    s.store[s.name] = s.buf

        def open_(name, mode):
            if 'r' in mode and name not in self.files:
                return None
            return F(self.files, name, mode)
        self.ctx = self.lua.table_from({
            'read8': lambda a: self.b[a], 'now': lambda: self.now,
            'emit': lambda k, d: self.events.append((k, d)),
            'path': 'mem.txt', 'open': open_})
        self.log = self.m.new(self.ctx)

    def hp(self, i, v):
        put16(self.b, 0xBAD+self.ids[i]*0xBE+0x11, v)

    def advance(self, frames):
        for _ in range(frames):
            self.now += 1
            self.log.tick()

    def battle(self):
        self.assertTrue(self.log.begin(self.lua.table_from({'floor': 30})))
        self.advance(10)
        self.hp(0, 60)                    # Einzeltreffer 40 %
        self.advance(40)
        self.hp(1, 70); self.advance(4); self.hp(2, 70); self.advance(4); self.hp(3, 70)  # Flaechenangriff
        self.advance(40)
        put16(self.b, 0x1500+0x11, 0)     # wir treffen
        self.advance(40)
        return self.log.finish('end')

    def test_summary_counts_actions_and_aoe(self):
        d = self.battle()
        self.assertIn('species=113/113', d)
        self.assertIn('enemy_actions=2', d)
        self.assertIn('aoe=1', d)
        self.assertIn('max_hit=0.400', d)
        self.assertIn('party_damage=0.325', d)   # 130 von 400
        self.assertIn('wiped=0', d)
        self.assertEqual(self.events[-1][0], 'battle_summary')

    def test_memory_persists_and_rates_danger(self):
        for _ in range(3):
            for i in range(4):
                self.hp(i, 100)
            self.battle()
        text = self.files['mem.txt']
        self.assertIn('113;3;', text)
        mem = self.m.parse_memory(text)
        d = self.m.danger(mem, 113, 3)
        self.assertAlmostEqual(d.per_enemy, 0.1625, places=3)  # 0.325 / 2 Gegner
        self.assertAlmostEqual(d.aoe, 1.0)
        loss, unknown = self.m.group_danger(mem, self.lua.table_from([113, 113, 7]), 3)
        self.assertAlmostEqual(loss, 0.325, places=3)
        self.assertEqual(unknown, 1)
        self.assertIsNone(self.m.danger(mem, 113, 4))           # zu wenig Kaempfe
        fresh = self.m.new(self.ctx)
        fresh.load()
        self.assertEqual(fresh.memory[113].battles, 3)

    def test_turn_queue_attributes_damage_to_acting_enemy(self):
        # 20.11. [US-Decomp]: 7E:00D5 zeigt auf den laufenden Eintrag der Warteschlange 7E:1B8C.
        b = self.b
        b[0x1B8C:0x1B8C+9] = bytes([0x01, 0, 0, 0x82, 0, 0, 0x81, 0, 0])  # Maxim, Gegner 1, Gegner 0
        self.log.begin(self.lua.table_from({'floor': 30}))
        self.advance(4)
        put16(b, 0xD5, 0x1B8C)             # Maxim handelt: Gegner verliert KP
        self.advance(4); put16(b, 0x1500+0x11, 60); self.advance(40)
        put16(b, 0xD5, 0x1B8F)             # Gegner Platz 1 trifft einen
        self.advance(4); self.hp(0, 70); self.advance(40)
        put16(b, 0xD5, 0x1B92)             # Gegner Platz 0: Flaechenangriff
        self.advance(4); self.hp(1, 80); self.advance(4); self.hp(2, 80); self.advance(40)
        put16(b, 0xD5, 0x0000)             # ausserhalb der Warteschlange: keine Zuordnung
        self.advance(4); self.hp(3, 90); self.advance(40)
        d = self.log.finish('end')
        self.assertIn('turn_check=3/0/1', d)
        self.assertIn('by_slot=0:113:0.100:1:1:0.200,1:113:0.075:1:0:0.300', d)
        self.assertEqual(self.m.enemy_slot(0x84), 2)
        self.assertIsNone(self.m.enemy_slot(0x10))
        self.assertIsNone(self.m.enemy_slot(0xFF))

    def test_capsule_damage_and_heals_are_attributed(self):
        # 27.11. Nutzer: wie viel Schaden macht das Kapselmonster? Handelnder 0x10 = Kapsel [US-Decomp].
        b = self.b
        b[0x11A3], b[0x11A4] = 5, 2                        # Fran, Klasse 2
        b[0x1B8C:0x1B8C+6] = bytes([0x10, 0, 0, 0x01, 0, 0])
        self.hp(1, 50)
        self.log.begin(self.lua.table_from({'floor': 12}))
        self.advance(4)
        put16(b, 0xD5, 0x1B8C)                             # Kapsel: Flaeche auf beide Gegner
        self.advance(4); put16(b, 0x1500+0x11, 50); self.advance(4); put16(b, 0x15C0+0x11, 60); self.advance(40)
        put16(b, 0xD5, 0x1B8F)                             # Maxim heilt
        self.advance(4); self.hp(1, 90); self.advance(40)
        put16(b, 0xD5, 0x0000)                             # ohne Zeiger: nicht zugeordnet
        self.advance(4); put16(b, 0x1500+0x11, 40); self.advance(40)
        d = self.log.finish('end')
        self.assertIn('by_actor=01:0:1:0:40:0:0,10:50:1:1:0:0:50', d)
        self.assertIn('unattributed=10', d)
        self.assertIn('capsule=5:2', d)
        lines = list(self.log.capsule_report().values())
        self.assertEqual(len(lines), 1)
        self.assertIn('id=5;form=2;battles=1;dmg=50;avg=50.0;share=0.833;actions=1;aoe=1', lines[0])

    def test_wipe_is_detected(self):
        self.log.begin(self.lua.table_from({'floor': 40}))
        for i in range(4):
            self.hp(i, 0)
        self.advance(30)
        d = self.log.finish('end')
        self.assertIn('wiped=1', d)
        self.assertEqual(self.m.parse_memory(self.files['mem.txt'])[113].wipes, 1)

    def test_wipe_detected_after_party_restored(self):
        # 03.12.: Das Spiel setzt die Gruppe am Eingang zurueck, bevor finish() liest.
        self.log.begin(self.lua.table_from({'floor': 75}))
        for i in range(4):
            self.hp(i, 0)
        self.advance(30)
        for i in range(4):
            self.hp(i, 100)
        d = self.log.finish('end')
        self.assertIn('wiped=1', d)
        self.assertIn('down=4', d)
        self.assertEqual(self.m.parse_memory(self.files['mem.txt'])[113].wipes, 1)

    def test_failed_flee_with_wipe_counts(self):
        self.log.begin(self.lua.table_from({'floor': 94}))
        for i in range(4):
            self.hp(i, 0)
        self.advance(30)
        d = self.log.finish('fled')
        self.assertIn('wiped=1', d)
        self.assertEqual(self.m.parse_memory(self.files['mem.txt'])[113].wipes, 1)

    def test_partial_knockout_is_no_wipe(self):
        self.log.begin(self.lua.table_from({'floor': 75}))
        for i in range(3):
            self.hp(i, 0)
        self.advance(30)
        d = self.log.finish('end')
        self.assertIn('wiped=0', d)

    def test_no_enemies_no_recording(self):
        put16(self.b, 0xA6E, 0)
        put16(self.b, 0xA70, 0)
        self.assertFalse(self.log.begin(self.lua.table_from({'floor': 1})))
        self.assertIsNone(self.log.finish('end'))


if __name__ == '__main__':
    unittest.main()
