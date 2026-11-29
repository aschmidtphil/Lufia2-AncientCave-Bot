"""23.11.: Kapselmonster fuettern gegen einen Menue-Simulator nach der Nutzerbeschreibung."""
import unittest

from test_live_monitor import LUA, LuaRuntime, put16


@unittest.skipUnless(LuaRuntime, 'lupa required')
class CapsuleFeedTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.eval('function(s) return assert(load(s))() end')(
            (LUA/'lufia_capsule_feed.lua').read_text(encoding='utf-8'))
        self.b = bytearray(0x20000)
        self.slots = {0: (2, 5), 3: (0x2A, 2), 7: (9, 1)}  # Kraftwasser, Wunschitem, Heilsirup
        self.write_inventory()
        # 25.11. DE: 7E:11AD (self.wants) ist nur der Zwischenspeicher; das Menue fuellt ihn mit true_wish.
        self.true_wish, self.wants, self.meter, self.next_wants = 0x2A, 0, 4, 0x30
        self.battles = 0
        self.screen, self.main = 'field', [0, 0]
        self.abs, self.top, self.marked = 0, 0, 255
        self.list_rows = 6
        self.wrong_record = False
        self.wrong_mark = False
        self.swallow_main = 0            # so viele Richtungsdruecke im Hauptmenue gehen verloren
        self.form = 1
        self.select_screen = True        # 25.11. Nutzer: KAPSEL -> Auswahl des Monsters -> A -> Futtermenue
        self.select_moves_capsule = False
        # 27.11. Nutzer: Auswahl = Futter / Weiter / Name (DE-Log Raster 3x1); Spalte wird gemerkt.
        self.sel_col, self.pick_col = 0, 0
        self.inputs, self.events = [], []
        self.held = set()
        # 27.11. Futterregel: Stufe je Item, Appetit, Balken (Klasse 1: <4 ->1, <8 ->2, <12 ->4, sonst 8).
        self.craving = 0
        self.tiers = {0x2A: 0, 0x50: 4, 0x60: 9}
        self.no_gain = False

    def write_inventory(self):
        for k in range(96):
            put16(self.b, 0x0A8D+2*k, 0)
        for k, (item, q) in self.slots.items():
            put16(self.b, 0x0A8D+2*k, item | (q << 9))

    def inventory(self):
        return {item: q for item, q in self.slots.values() if q > 0}

    def obs(self):
        t = self.lua.table_from
        party = t([t({'id': 0, 'hp': 50, 'mp': 10, 'status': 0})])
        return t({'phase': 'field_candidate' if self.screen == 'field' else 'menu_candidate',
                  'service_bank': 0x83 if self.screen == 'field' else 0x82,
                  'text_flags': 0 if self.screen == 'field' else 0x30, 'actor_flags': 0,
                  'battle': False, 'signature': 's', 'floor_raw': 5, 'x': 3, 'y': 4,
                  'party_valid': True, 'party': party, 'inventory': t(self.inventory()),
                  'capsule': t({'id': 0, 'form': self.form, 'valid': True, 'wants': self.wants, 'meter': self.meter,
                                'stored_form': self.craving, 'craving': self.craving, 'level': 9})})

    def menu(self, _r):
        t = self.lua.table_from
        if self.screen == 'main':
            return t({'cursor': 5, 'columns': 2, 'rows': 4, 'column': self.main[0], 'row': self.main[1],
                      'selection_index': self.main[0]+2*self.main[1], 'marked': 255, 'record_id': 0, 'top': 0})
        if self.screen == 'select':
            return t({'cursor': 6, 'columns': 3, 'rows': 1, 'column': self.sel_col, 'row': 0, 'selection_index': self.sel_col,
                      'marked': 255, 'record_id': 0, 'top': 0})
        if self.screen in ('pick', 'picked'):
            return t({'cursor': 7, 'columns': 7, 'rows': 1, 'column': self.pick_col, 'row': 0,
                      'selection_index': self.pick_col, 'marked': 255, 'record_id': 0, 'top': 0})
        if self.screen in ('list', 'selected'):
            # 27.11. DE: record_id (0x0A06) zeigt im Futtermenue den Wunsch, nicht das Item unter dem Cursor;
            # marked = 2*Platz nach dem ersten A (Peitsche Platz 4 -> 8).
            item = 1 if self.wrong_record else self.wants
            mark = 2*self.abs + (2 if self.wrong_mark else 0)
            return t({'cursor': 9, 'columns': 1, 'rows': self.list_rows, 'column': 0, 'row': self.abs-self.top,
                      'selection_index': self.abs-self.top, 'marked': mark if self.screen == 'selected' else 255,
                      'record_id': item, 'top': self.top})
        return t({'cursor': 0, 'columns': 0, 'rows': 0, 'column': -1, 'row': -1, 'marked': 255, 'record_id': 0, 'top': 0})

    def list_position(self, _r):
        if self.screen not in ('list', 'selected') or self.list_rows != 6:
            return None
        return self.lua.table_from({'absolute': self.abs, 'top': self.top, 'row': self.abs-self.top})

    def frame(self, pad):
        now = {k for k, v in dict(pad.items()).items() if v}
        for key in now-self.held:
            self.inputs.append((self.screen, key))
            s = self.screen
            if key == 'X' and s == 'field':
                self.screen = 'main'
            elif s == 'pick' and key in ('A', 'B'):
                self.b[0x11A3] = self.pick_col             # Nutzer: A oder B bestaetigt
                self.screen = 'picked'
            elif s == 'pick' and key in ('Left', 'Right'):
                self.pick_col = min(6, max(0, self.pick_col+(1 if key == 'Right' else -1)))
            elif s == 'select' and key in ('Left', 'Right'):
                self.sel_col = min(2, max(0, self.sel_col+(1 if key == 'Right' else -1)))
            elif s == 'select' and key == 'A' and self.sel_col == 1:
                self.screen, self.pick_col = 'pick', self.b[0x11A3]
            elif key == 'B':
                self.screen = {'picked': 'main', 'text': 'list', 'selected': 'list', 'list': 'select' if self.select_screen else 'main',
                               'select': 'main', 'main': 'field'}.get(s, s)
            elif key == 'A' and (s == 'main' and self.main == [0, 2] and not self.select_screen or s == 'select' and self.sel_col == 0):
                self.screen, self.abs, self.top = 'list', 0, 0
                self.wants = self.true_wish
                if s == 'select' and self.select_moves_capsule:
                    self.b[0x11A3] = 1
            elif key == 'A' and s == 'main' and self.main == [0, 2]:
                self.screen = 'select'
            elif key == 'A' and s == 'list':
                self.screen = 'selected'
            elif key == 'A' and s == 'selected':
                item, q = self.slots[self.abs]
                self.slots[self.abs] = (item, q-1)
                self.write_inventory()
                if item == 0x35:
                    self.meter += 8
                elif item != self.wants and item in self.tiers and self.tiers[item] >= self.craving:
                    if not self.no_gain:
                        self.meter += self.bars(1, self.tiers[item], False)
                    self.craving = self.tiers[item]
                elif item == self.wants and self.next_wants != self.wants:
                    self.true_wish = self.wants = self.next_wants
                    self.meter += 4
                self.screen = 'text'
            elif s == 'main' and key in ('Up', 'Down', 'Left', 'Right') and self.swallow_main > 0:
                self.swallow_main -= 1
            elif s == 'main' and key in ('Up', 'Down', 'Left', 'Right'):
                dx = {'Left': -1, 'Right': 1}.get(key, 0)
                dy = {'Up': -1, 'Down': 1}.get(key, 0)
                self.main = [min(1, max(0, self.main[0]+dx)), min(3, max(0, self.main[1]+dy))]
            elif s == 'list' and key in ('Up', 'Down'):
                self.abs = min(95, max(0, self.abs+(1 if key == 'Down' else -1)))
                self.top = min(max(self.top, self.abs-5), self.abs)
        self.held = now

    @staticmethod
    def bars(form, tier, wish):
        b = [1, 2, 4, 8][tier // 4] if form == 1 else 0
        return 3*b if wish else b

    def make_surplus(self, settled=True, protected=(), **opts):
        opts.setdefault('plan', False)     # alte Tests: alles sofort; Futterplan eigene Tests
        ctx = self.lua.table_from({'protected': lambda i: i in protected,'read8': lambda a: self.b[a], 'observe': self.obs, 'frame': self.frame,
                                   'epoch': lambda: 0, 'menu': self.menu, 'list_position': self.list_position,
                                   'battles': lambda: self.battles,
                                   'emit': lambda k, d: self.events.append((k, d)),
                                   'food': lambda i: self.lua.table_from({'tier': self.tiers[i], 'value': 100*self.tiers[i]+i})
                                   if i in self.tiers else None,
                                   'bars': lambda f, t, w: self.bars(f, t, w),
                                   'equipment_settled': lambda: settled,
                                   'names': lambda: self.lua.table_from({0x2A: 'Feuerball'})})
        return self.m.new(ctx, self.lua.table_from(opts))

    def fed_items(self):
        return [int(d.split(';')[0][5:]) for k, d in self.events if k == 'capsule_fed']

    def test_surplus_items_are_fed_in_ascending_tier_and_supplies_kept(self):
        self.slots.update({10: (0x60, 1), 11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55                          # Wunsch nicht im Beutel
        result = self.make_surplus().run()
        self.assertEqual(result, ('fed', 0x2A), self.events)
        self.assertEqual(self.fed_items(), [0x2A, 0x2A, 0x50, 0x60])
        self.assertEqual(self.slots[0], (2, 5))        # Kraftwasser bleibt
        self.assertEqual(self.slots[7], (9, 1))        # Heilsirup bleibt
        self.assertEqual(self.meter, 4+1+1+2+4)
        self.assertEqual(self.craving, 9)
        self.assertEqual(self.screen, 'field')
        fed = [d for k, d in self.events if k == 'capsule_fed']
        self.assertIn('predicted=4;gained=4', fed[-1])

    def test_items_below_craving_are_not_fed(self):
        self.slots.update({10: (0x60, 1), 11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        self.craving = 5
        self.make_surplus().run()
        self.assertEqual(self.fed_items(), [0x60])
        self.assertEqual(self.slots[3], (0x2A, 2))

    def test_wish_goes_first_and_counts_triple(self):
        self.slots.update({11: (0x50, 1)})
        self.write_inventory()
        self.make_surplus().run()                      # true_wish 0x2A ist im Beutel
        self.assertEqual(self.fed_items()[0], 0x2A)
        first = [d for k, d in self.events if k == 'capsule_feed_start'][0]
        self.assertIn('predicted=3;wish=1', first)

    def test_no_surplus_feeding_before_optimal_ran(self):
        self.slots.update({10: (0x60, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        self.assertEqual(self.make_surplus(settled=False).run(), ('peeked', 0x55))
        self.assertEqual(self.slots[10], (0x60, 1))

    def test_rule_mismatch_falls_back_to_wish_only(self):
        self.slots.update({10: (0x60, 1), 11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        self.no_gain = True
        feeder = self.make_surplus()
        feeder.run()
        self.assertEqual(len(self.fed_items()), 2)
        self.assertTrue(feeder.surplus_off)
        self.assertEqual(self.slots[10], (0x60, 1))

    def test_record_shows_wish_but_surplus_item_is_still_fed(self):
        # 27.11. DE-Lauf 203732: vorher scheiterte jedes Nicht-Wunsch-Futter an capsule_record_mismatch.
        self.slots.update({11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        feeder = self.make_surplus()
        feeder.run()
        self.assertIn(0x50, self.fed_items())
        self.assertFalse(any(k == 'capsule_fault' for k, _ in self.events), self.events)

    def test_wrong_mark_stops_only_surplus_feeding_and_wishes_continue(self):
        self.slots.update({11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        self.wrong_mark = True
        feeder = self.make_surplus()
        for n in range(3):
            self.battles = n
            feeder.run()
        self.assertEqual(self.slots[11], (0x50, 1))        # nie verfuettert
        self.assertTrue(feeder.nonwish_off)
        self.assertFalse(feeder.disabled)
        self.assertEqual(self.screen, 'field')
        self.true_wish = 0x2A                              # Wunsch im Beutel: wird weiter gefuettert
        self.battles = 9
        self.assertEqual(feeder.run(), ('fed', 0x2A))

    def test_plan_holds_expensive_food_until_it_completes_the_meter(self):
        # 27.11. Nutzer: wertvolles Futter erst, wenn es zur Entwicklung reicht.
        self.slots.update({10: (0x60, 1), 11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        feeder = self.make_surplus(plan=True)
        feeder.run()
        self.assertEqual(self.fed_items(), [0x2A, 0x2A])  # Appetit 0 = Stufe 0: frei
        self.assertEqual(self.slots[10], (0x60, 1))       # 6+2+4 < 32: zurueckhalten
        self.assertEqual(self.slots[11], (0x50, 1))
        self.assertTrue(any(k == 'capsule_hold' for k, _ in self.events), self.events)
        self.meter, self.battles = 26, 1                   # jetzt reicht es: 26+2+4 = 32
        feeder.run()
        self.assertEqual(self.fed_items()[2:], [0x50, 0x60])
        starts = [d for k, d in self.events if k == 'capsule_feed_start']
        self.assertIn('reason=evolve', starts[-1])

    def test_plan_feeds_food_at_current_craving_freely(self):
        self.slots = {0: (2, 5), 11: (0x50, 1)}
        self.write_inventory()
        self.true_wish, self.craving = 0x55, 4
        self.make_surplus(plan=True).run()
        self.assertEqual(self.fed_items(), [0x50])          # Stufe 4 = Appetit 4
        starts = [d for k, d in self.events if k == 'capsule_feed_start']
        self.assertIn('reason=free', starts[0])

    def test_blue_items_are_never_fed(self):
        self.slots.update({11: (0x50, 1)})
        self.write_inventory()
        self.true_wish = 0x55
        self.make_surplus(protected={0x50, 0x2A}).run()
        self.assertEqual(self.fed_items(), [])
        self.true_wish, self.battles = 0x50, 1             # auch nicht als Wunsch
        self.make_surplus(protected={0x50, 0x2A}).run()
        self.assertEqual(self.slots[11], (0x50, 1))

    def test_switch_capsule_monster_via_weiter_then_feed_resets_column(self):
        # 27.11. Nutzer: X, 2x Runter, A, Rechts (Weiter), A, Rechts/Links bis zum Ziel, A, B, B.
        self.b[0x11A3] = 0                                  # Avor aktiv
        feeder = self.make()
        self.assertEqual(feeder.switch(1), 'switched', self.events)   # Basuk
        self.assertEqual(self.b[0x11A3], 1)
        self.assertEqual(self.screen, 'field')
        self.assertEqual(self.sel_col, 1)                   # Spiel merkt sich "Weiter"
        self.battles = 1
        self.assertEqual(feeder.run(), ('fed', 0x2A), self.events)   # Futter trotzdem: erst nach links
        self.assertIn(('select', 'Left'), self.inputs)
        self.assertEqual(self.b[0x11A3], 1)

    def test_switch_target_is_applied_once_on_first_run(self):
        self.b[0x11A3] = 5                                  # Fran aktiv
        feeder = self.make()
        feeder.switch_target = 1
        feeder.run()
        self.assertEqual(self.b[0x11A3], 1)
        self.assertTrue(any(k == 'capsule_switched' for k, _ in self.events), self.events)
        self.assertEqual(self.screen, 'field')

    def make(self, **opts):
        ctx = self.lua.table_from({'read8': lambda a: self.b[a], 'observe': self.obs, 'frame': self.frame,
                                   'epoch': lambda: 0, 'menu': self.menu, 'list_position': self.list_position,
                                   'battles': lambda: self.battles,
                                   'emit': lambda k, d: self.events.append((k, d)),
                                   'names': lambda: self.lua.table_from({0x2A: 'Feuerball'})})
        return self.m.new(ctx, self.lua.table_from(opts))

    def test_feeds_wanted_item_through_capsule_menu(self):
        feeder = self.make()
        self.assertEqual(feeder.run(), ('fed', 0x2A), self.events)
        self.assertEqual(self.slots[3], (0x2A, 1))
        self.assertEqual(self.slots[0], (2, 5))
        self.assertEqual(self.screen, 'field')
        self.assertEqual(self.inputs[0], ('field', 'X'))
        self.assertIn(('main', 'A'), self.inputs)          # KAPSEL bei (0,2) bestaetigt
        fed = [d for k, d in self.events if k == 'capsule_fed']
        self.assertTrue(fed and 'liked=1' in fed[0] and 'meter=4>8' in fed[0], self.events)
        self.assertTrue(any(k == 'capsule_state' and 'name=Feuerball' in d for k, d in self.events))

    def test_peeks_once_per_battle_and_closes_without_the_item(self):
        self.true_wish = 0x55
        feeder = self.make()
        self.assertEqual(feeder.run(), ('peeked', 0x55))
        self.assertEqual(self.screen, 'field')
        n = len(self.inputs)
        self.assertEqual(feeder.run(), ('skipped', 'checked'))   # ohne neuen Kampf kein Menue
        self.assertEqual(len(self.inputs), n)
        self.battles = 1                                           # nach dem Kampf: neuer Wunsch
        self.true_wish = 0x2A
        self.assertEqual(feeder.run(), ('fed', 0x2A))

    def test_revival_items_are_kept(self):
        self.true_wish = 9
        self.assertEqual(self.make().run(), ('peeked', 9))
        self.assertEqual(self.slots[7], (9, 1))

    def test_unknown_list_layout_closes_menu_and_disables(self):
        self.list_rows = 8
        feeder = self.make()
        result = feeder.run()
        self.assertEqual(result[0], 'fault')
        self.assertIn('capsule_list_unknown', result[1])
        self.assertEqual(self.screen, 'field')
        self.assertEqual(self.slots[3], (0x2A, 2))
        self.assertFalse(feeder.disabled)              # 25.11.: ein sauberer Abbruch schaltet nicht ab
        for n in (1, 2):
            self.battles = n
            self.assertEqual(feeder.run()[0], 'fault')
        self.assertTrue(feeder.disabled)               # nach drei Fehlern fuer den Lauf aus
        self.battles = 3
        self.assertEqual(feeder.run(), 'disabled')

    def test_capsule_selection_needs_second_a_and_keeps_active_monster(self):
        feeder = self.make()
        self.assertEqual(feeder.run(), ('fed', 0x2A), self.events)
        self.assertIn(('select', 'A'), self.inputs)
        self.assertTrue(any(k == 'capsule_select_stage' for k, _ in self.events))
        self.assertEqual(self.screen, 'field')
        # Wechselt das aktive Monster wider Erwarten: kein Fuettern, sofort aus.
        self.setUp()
        self.select_moves_capsule = True
        feeder = self.make()
        result = feeder.run()
        self.assertEqual(result[0], 'fault')
        self.assertIn('capsule_changed', result[1])
        self.assertTrue(feeder.disabled)
        self.assertEqual(self.slots[3], (0x2A, 2))

    def test_without_selection_screen_single_a_still_works(self):
        self.select_screen = False
        self.assertEqual(self.make().run(), ('fed', 0x2A), self.events)

    def test_swallowed_first_press_in_main_menu_is_retried(self):
        # 25.11. Lauf 200224 Frame 76: erstes Down im frisch geoeffneten Menue griff nicht.
        self.swallow_main = 1
        feeder = self.make()
        self.assertEqual(feeder.run(), ('fed', 0x2A), self.events)
        self.assertTrue(any(k == 'capsule_input_retry' for k, _ in self.events))

    def test_magic_fruit_is_fed_first_regardless_of_wish(self):
        self.slots[5] = (0x35, 2)                      # 2x Zauberfrucht
        self.write_inventory()
        self.true_wish = 0x55                          # Wunsch nicht im Beutel
        feeder = self.make()
        self.assertEqual(feeder.run(), ('fed', 0x35), self.events)
        self.assertEqual(self.slots[5], (0x35, 1))
        fed = [d for k, d in self.events if k == 'capsule_fed']
        self.assertIn('fruit=1', fed[0])
        self.assertIn('meter=4>12', fed[0])
        self.form = 4                                  # Klasse 4: nicht mehr hungrig -> keine Frucht
        self.battles = 1
        self.assertEqual(feeder.run(), ('peeked', 0x55))
        self.assertEqual(self.slots[5], (0x35, 1))

    def test_wrong_item_under_cursor_is_never_fed(self):
        self.wrong_record = True
        result = self.make().run()
        self.assertEqual(result[0], 'fault')
        self.assertIn('capsule_record_mismatch', result[1])
        self.assertEqual(self.slots[3], (0x2A, 2))
        self.assertEqual(self.screen, 'field')

    def test_disliked_item_is_retried_only_after_the_wish_changed(self):
        self.next_wants = 0x2A          # Wunsch bleibt gleich ("Pfui")
        self.slots[3] = (0x2A, 3)
        self.write_inventory()
        feeder = self.make()
        self.assertEqual(feeder.run(), ('fed', 0x2A))
        self.battles = 1                # gleicher Wunsch nach dem Kampf: nicht noch einmal
        self.assertEqual(feeder.run(), ('peeked', 0x2A))
        self.battles = 2
        self.true_wish = 0x55
        self.assertEqual(feeder.run(), ('peeked', 0x55))
        self.battles = 3
        self.true_wish = 0x2A           # Wunsch kommt zurueck -> erneut versuchen
        self.assertEqual(feeder.run(), ('fed', 0x2A))

if __name__ == '__main__':
    unittest.main()
