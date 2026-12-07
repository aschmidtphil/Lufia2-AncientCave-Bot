"""Loot scores, directed routes and bounded physical chest interactions."""
from contextlib import chdir
from pathlib import Path
import tempfile
import unittest

from test_live_monitor import LUA, LuaRuntime, put16, synthetic


@unittest.skipUnless(LuaRuntime, 'lupa required')
class LootTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.core = load((LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.loot = load((LUA/'lufia_loot.lua').read_text(encoding='utf-8'))
        self.values = load((LUA/'lufia_loot_values.lua').read_text(encoding='utf-8'))
        self.b = synthetic()
        put16(self.b, 0xBBE, 60)
        self.b[0x1E734] = 1
        self.b[0x1E736], self.b[0x1E73E] = 3, 2
        put16(self.b, 0x1E746, 0x801D)  # Rally
        self.b[0x4000+2*96+3] = 2
        self.memory = self.lua.table_from({'points': 0})
        self.frames = 0
        self.epoch = 0
        self.inputs = []
        self.last_key = None
        self.open_effect = 'normal'
        self.on_frame = lambda: None

    def obs(self):
        return self.core.decode(lambda a: self.b[a])

    def edge(self, x, y, nx, ny, d):
        return 1 <= nx <= 5 and 1 <= ny <= 3 and self.b[0x4000+ny*96+nx] not in [2, 3, 0x30]

    def analysis(self):
        return self.core.analyze_routes(self.obs(), self.edge, self.lua.table())

    def choose(self, analysis=None):
        return self.loot.choose(self.obs(), analysis or self.analysis(), self.memory, self.values)

    def frame(self, buttons):
        self.frames += 1
        if self.frames > 500:
            raise AssertionError('unbounded chest opening')
        key = next(iter(dict(buttons.items())), None)
        if key and key != self.last_key:
            self.inputs.append(key)
            if key == 'A' and self.open_effect != 'none':
                self.b[0x1E733] = 1
                if self.open_effect == 'normal':
                    self.b[0xBAD+0x96] = 0x1D
                self.b[0x622] = 0x21
        self.last_key = key
        if self.frames > 50:
            self.b[0x622] = 0x20
        self.on_frame()

    def opening(self):
        self.b[0x4000+97] = 0
        self.b[0x6BA], self.b[0x6E2] = 3, 1
        self.b[0x4000+99] = 1
        ctx = self.lua.table_from({'observe': self.obs, 'read8': lambda a: self.b[a],
                                   'epoch': lambda: self.epoch, 'frame': self.frame})
        return self.loot.open(ctx, self.obs().chests[1])

    def test_rally_and_blue_chest_are_worth_more_than_frypan(self):
        o = self.obs()
        values = [self.loot.value(o, self.core.reward(raw), self.values) for raw in [0x801D, 0x8030, 0x4037, 0x37]]
        self.assertEqual(values[0], 160)
        self.assertEqual(values[2:], [122, 2])
        self.assertGreater(values[0], values[-1])

    def test_fixed_heal_items_lose_value_on_later_floors(self):
        # 29.11. [Nutzer]: Hi-Potion (~90 KP) lohnt spaeter das Risiko nicht mehr.
        o = self.obs()
        c = self.core.reward(0x03)
        def at(floor):
            o.loot_floor = floor
            return self.loot.value(o, c, self.values)
        self.assertEqual(at(10), 45)
        self.assertAlmostEqual(at(27.5), 22.5)
        self.assertEqual(at(40), 0)
        self.assertEqual(at(60), 0)
        o.loot_floor = 60
        self.assertEqual(self.loot.value(o, self.core.reward(0x09), self.values), 140)  # Heilsirup bleibt

    def test_magic_syrup_is_worth_at_most_a_fifth_of_miracle_later(self):
        # 05.12. [Nutzer]: Zaubersirup (7) spaeter hoechstens 1/5 eines Heilsirups (9); anfangs voller Wert.
        o = self.obs()
        def at(item, floor):
            o.loot_floor = floor
            return self.loot.value(o, self.core.reward(item), self.values)
        self.assertEqual(at(0x07, 20), 55)
        self.assertAlmostEqual(at(0x07, 60), 28)
        self.assertLessEqual(at(0x07, 60), at(0x09, 60) / 5)
        self.assertLess(at(0x06, 60), at(0x07, 60))

    def test_recommended_mid_game_weapon_loses_priority_deep(self):
        # 05.12. Serie 5 Lauf 9 Etage 85: Kristallstab (0x084) als Prioritaet -> 4 Kaempfe, nie geholt.
        o = self.obs()
        o.loot_floor = 30
        self.assertEqual(self.loot.priority_item(o, self.core.reward(0x084), self.values), 150)
        o.loot_floor = 84
        self.assertIsNone(self.loot.priority_item(o, self.core.reward(0x084), self.values))
        self.assertEqual(self.loot.priority_item(o, self.core.reward(0x02C), self.values), 1000)  # Fluchheiler bleibt

    def test_first_attack_spell_gets_bonus(self):
        # 30.11. [Video-Tafel 1-10]: "offensive spell (for cores)".
        o = self.obs()
        v = self.loot.value(o, self.core.reward(0x8003), self.values)  # Funke, niemand kennt einen Angriffszauber
        # 01.12.: Funke nach Staerke (35) + Bonus fuer den ersten Angriffszauber
        self.assertEqual(v, self.values.spells[0x03] + self.values.first_attack_spell_bonus)

    def test_known_spell_has_reduced_value(self):
        self.b[0xBAD+0x96] = 0x1D
        self.assertEqual(self.loot.value(self.obs(), self.obs().chests[1], self.values), 24)

    def test_long_frypan_detour_is_rejected_but_rally_is_selected(self):
        analysis = self.analysis()
        analysis.chests[0].detour = 30
        selected, _ = self.choose(analysis)
        self.assertEqual(selected.chest.id, 0x1D)
        put16(self.b, 0x1E746, 0x37)
        selected, _ = self.choose(analysis)
        self.assertIsNone(selected)

    def test_one_enemy_is_allowed_for_healthy_early_party(self):
        analysis = self.analysis()
        analysis.chests[0].on = 1
        analysis.chests[0].enemies_on = 1
        self.assertIsNotNone(self.choose(analysis)[0])

    def test_several_enemies_or_low_combat_health_rule_out_contact(self):
        self.values.early = None  # Grundregeln ohne Fruehphase
        analysis = self.analysis()
        analysis.chests[0].enemies_on = 3
        self.assertIsNone(self.choose(analysis)[0])
        analysis.chests[0].enemies_on = 1
        put16(self.b, 0xBBE, 36)
        self.assertIsNone(self.choose(analysis)[0])

    def test_early_phase_ignores_combat_health_rule(self):
        # 25.11. Nutzer: bis Etage 20 keine 70-%-Regel fuer Gegner im Weg.
        put16(self.b, 0xBBE, 36)                    # 36/60 = 60 %
        put16(self.b, 0x1E746, 0x48)
        analysis = self.analysis()
        analysis.chests[0].enemies_on = 1
        self.assertIsNotNone(self.choose(analysis)[0])         # Fruehphase (Standardwerte)
        self.values.early = None
        self.values.late_items = None
        self.memory = self.lua.table_from({'points': 0})      # ohne Zielhysterese aus dem ersten Aufruf
        analysis = self.analysis()
        analysis.chests[0].enemies_on = 1
        self.assertIsNone(self.choose(analysis)[0])            # spaeter gilt sie weiter
        self.assertEqual(self.memory.why[0], 'combat_health')

    def test_blue_chest_allows_contact_below_combat_health(self):
        # 20.11. Lauf 191152 Etage 17: Party 66 %, ein Gegner auf dem Weg, blaue Truhe verworfen.
        self.values.early = None
        put16(self.b, 0xBBE, 40)              # 40/60 = 67 %
        put16(self.b, 0x1E746, 0x48)          # gewoehnliche Truhe
        analysis = self.analysis()
        analysis.chests[0].enemies_on = 1
        self.assertIsNone(self.choose(analysis)[0])
        self.assertEqual(self.memory.why[0], 'combat_health')
        put16(self.b, 0x1E746, 0x4048)        # gleiche Truhe, blau
        analysis = self.analysis()
        analysis.chests[0].enemies_on = 1
        self.assertIsNotNone(self.choose(analysis)[0])
        self.assertIsNone(self.memory.why[0])
        put16(self.b, 0xBBE, 15)              # 25 %: auch blau nicht
        analysis = self.analysis()
        analysis.chests[0].enemies_on = 1
        self.assertIsNone(self.choose(analysis)[0])
        self.assertEqual(self.memory.why[0], 'health')

    def test_after_early_phase_only_wanted_chests(self):
        # 22.11. Nutzer: nach Etage 20 nur Zauber, blaue Truhen, gute Verbrauchsitems, bessere Ausruestung.
        self.values.early = None
        for raw, wanted in [(0x02, False), (0x4002, True), (0x08, True), (0x09, True), (0x37, False),
                            (0x35, True)]:   # 25.11.: Zauberfrucht fuers Kapselmonster
            put16(self.b, 0x1E746, raw)
            analysis = self.analysis()
            choice = self.choose(analysis)[0]
            if wanted:
                self.assertIsNotNone(choice, hex(raw))
            else:
                self.assertIsNone(choice, hex(raw))
                self.assertEqual(self.memory.why[0], 'not_wanted', hex(raw))
        put16(self.b, 0x1E746, 0x48)                          # Ausruestung ohne festen Wert
        self.assertIsNone(self.choose(self.analysis())[0])     # ohne ROM-Bewertung: nicht gewollt
        self.values.equipment_value = lambda o, ident: 40     # verbessert jemanden
        self.assertIsNotNone(self.choose(self.analysis())[0])
        self.values.equipment_value = lambda o, ident: 2      # Duplikat / keine Verbesserung
        self.assertIsNone(self.choose(self.analysis())[0])

    def test_ordinary_item_with_moderate_detour_is_collected(self):
        self.values.late_items = None  # allgemeine Grenzen, ohne Spaetphasen-Liste
        self.values.early = None  # Grundregeln ohne Fruehphase
        put16(self.b, 0x1E746, 0x48)
        analysis = self.analysis()
        analysis.chests[0].detour = 80
        self.assertIsNotNone(self.choose(analysis)[0])
        analysis.chests[0].detour = 121
        self.assertIsNone(self.choose(analysis)[0])

    def test_late_floor_and_completed_explicit_checklist_switch_policy(self):
        self.values.early = None  # Grundregeln ohne Fruehphase
        self.values.late_items = None  # allgemeine Grenzen, ohne Spaetphasen-Liste
        put16(self.b, 0x1E746, 0x48)
        analysis = self.analysis()
        analysis.chests[0].detour = 30
        self.assertIsNotNone(self.choose(analysis)[0])
        self.b[0x1E696] = 42  # source-based header: next floor
        analysis = self.analysis()
        analysis.chests[0].detour = 30
        self.assertIsNone(self.choose(analysis)[0])
        self.b[0x1E696] = 2
        analysis = self.analysis()
        analysis.chests[0].detour = 30
        self.values.required_items = self.lua.table_from([0x48])
        put16(self.b, 0xA8D, 0x248)
        self.assertIsNone(self.choose(analysis)[0])
        self.assertEqual(self.memory.mode, 'Zuegig absteigen')

    def test_analysis_paths_and_reverse_distances(self):
        o = self.obs()
        a = self.analysis()
        self.assertEqual(len(a.path_to(o.x, o.y)), 0)
        free = [(x, y) for x in range(1, 6) for y in range(1, 4)
                if self.b[0x4000+y*96+x] not in [2, 3, 0x30] and (x, y) != (o.sx, o.sy)]
        for x, y in free:
            p = a.path_to(x, y)
            if p is None:
                continue
            cx, cy = o.x, o.y
            for d in p.values():
                cx, cy = cx+d.dx, cy+d.dy
            self.assertEqual((cx, cy), (x, y))
            self.assertEqual(a.steps_between(o.x, o.y, x, y), len(p))

    def test_empty_checklist_never_means_all_important_items_owned(self):
        self.assertFalse(self.loot.collection_ready(self.obs(), self.values))

    def test_stale_route_from_another_floor_is_rejected(self):
        analysis = self.analysis()
        self.b[0x1E696] += 1
        self.assertIsNone(self.choose(analysis)[0])

    def test_exhausted_target_does_not_hide_another_chest(self):
        self.choose()
        self.memory.moves = self.values.max_target_moves
        self.b[0x1E734] = 2
        self.b[0x1E737], self.b[0x1E73F] = 4, 3
        put16(self.b, 0x1E748, 0x48)
        self.b[0x4000+3*96+4] = 2
        selected, _ = self.choose()
        self.assertIsNotNone(selected)
        self.assertEqual(selected.chest.index, 1)

    def test_known_spell_is_not_collected_again(self):
        self.b[0xBAD+0x96] = 0x1D
        self.assertIsNone(self.choose()[0])

    def test_four_missing_priority_spells_stay_goals_after_floor_forty(self):
        self.b[0x1E696] = 70
        for ident in (0x19, 0x1A, 0x1D, 0x1E):
            with self.subTest(spell=ident):
                put16(self.b, 0x1E746, 0x8000 | ident)
                a = self.analysis();a.chests[0].detour = 150
                self.assertIsNotNone(self.choose(a)[0])
                a.chests[0].detour = 161
                self.assertIsNone(self.choose(a)[0])

    def test_priority_spell_does_not_override_health_or_enemy_limits(self):
        self.b[0x1E696] = 70
        a = self.analysis();a.chests[0].enemies_on = 1
        self.assertIsNone(self.choose(a)[0])
        a.chests[0].enemies_on = 0
        put16(self.b, 0xBBE, 10)
        self.assertIsNone(self.choose(a)[0])

    def test_low_health_can_collect_short_safe_strong_when_caster_has_mp(self):
        put16(self.b, 0x1E746, 0x8019)
        put16(self.b, 0xBBE, 10)
        put16(self.b, 0xBAD+0x13, 3)
        put16(self.b, 0xBAD+0x27, 3)
        a = self.analysis()
        self.assertIsNotNone(self.choose(a)[0])
        a.chests[0].detour = 121                     # 24.11.: Nachschub bis 120 Schritte Umweg
        self.assertIsNone(self.choose(a)[0])
        a.chests[0].detour = 0
        a.chests[0].enemies_on = 2                   # ... und hoechstens ein Gegner im Weg
        self.assertIsNone(self.choose(a)[0])

    def test_fallen_member_can_trigger_close_rally_when_live_caster_has_mp(self):
        put16(self.b, 0xBAD+0x13, 10)
        put16(self.b, 0xBAD+0x27, 10)
        o = self.obs()
        o.party[2] = self.lua.table_from({'id': 5, 'valid': True, 'hp': 0, 'max_hp': 100,
                                        'status': 4, 'spells': self.lua.table(), 'equipment': self.lua.table()})
        self.assertIsNotNone(self.loot.choose(o, self.analysis(), self.memory, self.values)[0])
        o.party[1].mp = 9
        self.assertIsNone(self.loot.choose(o, self.analysis(), self.memory, self.values)[0])

    def test_risk_weighted_path_can_walk_around_enemy(self):
        enemies = self.lua.table_from([self.lua.table_from({'x': 2, 'y': 1})])
        safe = self.core.analyze_routes(self.obs(), self.edge, enemies,
                                       self.lua.table_from({'enemy_cost': 12, 'near_cost': 0}))
        self.assertEqual(safe.chests[0].enemies_on, 0)
        self.assertEqual(safe.direct, 4)

    def test_low_health_prevents_optional_detour(self):
        put16(self.b, 0xBBE, 10)
        self.assertIsNone(self.choose()[0])

    def test_low_health_can_collect_close_safe_healing_item(self):
        put16(self.b, 0xBBE, 10)
        put16(self.b, 0x1E746, 2)
        self.assertIsNotNone(self.choose()[0])
        a = self.analysis()
        a.chests[0].detour = 121
        self.assertIsNone(self.choose(a)[0])
        a.chests[0].detour = 60
        a.chests[0].enemies_on = 1
        self.assertIsNotNone(self.choose(a)[0])      # 24.11.: ein Gegner im Weg ist erlaubt

    def test_fallen_member_can_trigger_safe_regain_chest(self):
        put16(self.b, 0x1E746, 8)
        o = self.obs()
        o.party[2] = self.lua.table_from({'id': 5, 'valid': True, 'hp': 0, 'max_hp': 100,
                                        'status': 4, 'spells': self.lua.table(), 'equipment': self.lua.table()})
        a = self.analysis()
        selected, _ = self.loot.choose(o, a, self.memory, self.values)
        self.assertEqual(selected.chest.id, 8)
        a.chests[0].enemies_on = 2
        self.assertIsNone(self.loot.choose(o, a, self.memory, self.values)[0])

    def test_battered_party_collects_miracle_chest(self):
        # 24.11. Nutzer: Lauf 210046 - Maxim 7/108, Heilsirup-Truhe liegen gelassen.
        put16(self.b, 0xBBE, 4)                      # 4/60 KP
        put16(self.b, 0x1E746, 9)                    # Heilsirup
        a = self.analysis()
        a.chests[0].enemies_on = 1
        self.assertIsNotNone(self.choose(a)[0])
        put16(self.b, 0x1E746, 0x48)                 # gewoehnliche Ausruestung: nicht in der Notlage
        a = self.analysis()
        self.assertIsNone(self.choose(a)[0])
        self.assertEqual(self.memory.why[0], 'health')

    def test_open_and_failed_chests_are_not_retargeted(self):
        self.choose()
        self.memory.failed[0] = True
        self.assertIsNone(self.choose()[0])
        self.b[0x1E733] = 1
        self.assertIsNone(self.choose()[0])

    def test_target_move_budget_is_bounded(self):
        self.choose()
        self.memory.moves = 300
        self.assertIsNone(self.choose()[0])
        self.assertTrue(self.memory.failed[0])

    def test_path_ends_adjacent_and_does_not_step_on_stairs(self):
        selected, _ = self.choose()
        x, y = 1, 1
        for d in selected.route.path.values():
            x, y = x+d.dx, y+d.dy
            self.assertNotEqual((x, y), (5, 1))
            self.assertNotEqual((x, y), (3, 2))
        self.assertEqual(abs(x-3)+abs(y-2), 1)

    def test_opening_waits_for_mask_and_confirms_learned_spell(self):
        outcome, result = self.opening()
        self.assertEqual(outcome, 'opened')
        self.assertTrue(result.received)
        self.assertEqual(self.inputs, ['Down', 'A'])
        self.assertEqual(self.b[0x622], 0x20)

    def test_mask_alone_does_not_count_as_received_reward(self):
        self.open_effect = 'no_reward'
        outcome, result = self.opening()
        self.assertEqual(outcome, 'opened')
        self.assertFalse(result.received)

    def test_unconfirmed_chest_tile_sends_no_button(self):
        self.b[0x4000+2*96+3] = 0
        self.assertEqual(self.opening(), ('skipped', 'chest_tile_not_confirmed'))
        self.assertEqual(self.inputs, [])

    def test_missing_opening_uses_one_a_and_a_bounded_wait(self):
        self.open_effect = 'none'
        self.assertEqual(self.opening()[0], 'opening_not_observed')
        self.assertEqual(self.inputs.count('A'), 1)

    def test_interruption_does_not_send_a_after_battle_or_takeover(self):
        for interruption in ['battle', 'paused']:
            with self.subTest(interruption=interruption):
                self.setUp()
                def interrupt():
                    if interruption == 'battle':
                        self.b[0xA13] = 255
                    else:
                        self.epoch = 1
                self.on_frame = interrupt
                self.assertEqual(self.opening()[0], interruption)
                self.assertNotIn('A', self.inputs)

    def test_new_bot_collects_useful_chests_on_target_floor_and_leaves_junk(self):
        # Small room using the real bot's map and edge guards.
        self.b[0x4000+97] = 0
        self.b[0x6BA], self.b[0x6E2] = 10, 11
        self.b[0x1E6A9], self.b[0x1E6AA] = 10, 11
        self.b[0x1E6AB], self.b[0x1E6AC] = 15, 11
        scene = [(12, 12, 0x801D), (14, 12, 0x48), (18, 12, 0x37)]
        self.b[0x1E734] = len(scene)
        for i, (cx, cy, raw) in enumerate(scene):
            self.b[0x1E736+i], self.b[0x1E73E+i] = cx, cy
            put16(self.b, 0x1E746+2*i, raw)
            self.b[0x4000+cy*96+cx] = 2
        self.b[0x4000+2*96+3] = 0
        self.b[0x4000+11*96+10] = 1
        for x in range(6, 20):
            self.b[0x4000+10*96+x] = 0x30
        pad = {}
        facing = (0, 0)
        prior_a = False
        def set_pad(buttons, port):
            nonlocal pad
            pad = dict(buttons.items())
        def advance():
            nonlocal facing, prior_a
            self.frames += 1
            if self.frames > 2000:
                raise AssertionError('unbounded bot interaction')
            for key, dx, dy in [('Right', 1, 0), ('Left', -1, 0), ('Down', 0, 1), ('Up', 0, -1)]:
                if pad.get(key):
                    facing = (dx, dy)
                    x, y = self.b[0x6BA], self.b[0x6E2]
                    if (x+dx, y+dy) not in [(cx, cy) for cx, cy, _ in scene]:
                        self.b[0x4000+y*96+x] = 0
                        self.b[0x6BA], self.b[0x6E2] = x+dx, y+dy
                        self.b[0x4000+(y+dy)*96+x+dx] = 1
            if pad.get('A') and not prior_a:
                pos = (self.b[0x6BA]+facing[0], self.b[0x6E2]+facing[1])
                for i, (cx, cy, raw) in enumerate(scene):
                    if pos == (cx, cy):
                        self.assertFalse(self.b[0x1E733] & (1 << i), 'reopened a chest')
                        self.b[0x1E733] |= 1 << i
                        if raw == 0x801D:
                            self.b[0xBAD+0x96] = 0x1D
                        else:
                            put16(self.b, 0xA8D+2*i, (1 << 9) | raw)
                        break
                else:
                    self.fail('A outside a confirmed chest interaction')
            prior_a = bool(pad.get('A'))
        self.lua.globals().memory = self.lua.table_from({'read_u8': lambda a, d: self.b[a]})
        self.lua.globals().joypad = self.lua.table_from({'set': set_pad})
        self.lua.globals().emu = self.lua.table_from({'framecount': lambda: self.frames, 'frameadvance': advance})
        self.lua.globals().console = self.lua.table_from({'log': lambda s: None})
        script = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        script = script.replace('DISPLAY_OVERLAY = true,', 'DISPLAY_OVERLAY = false,').replace('MAX_ACTIONS = 20000,', 'MAX_ACTIONS = 12,')
        # Starting on the target floor must still collect the chest before success.
        script = script.replace('TARGET_FLOOR = 99,', 'TARGET_FLOOR = 1,').replace('AUTO_EQUIP = true,', 'AUTO_EQUIP = false,')
        script = script.replace('LOOT_TARGET_FLOOR = false,', 'LOOT_TARGET_FLOOR = true,')
        script = script.replace('AUTO_HEAL = true,', 'AUTO_HEAL = false,').replace('RUN_RECORD = true,', 'RUN_RECORD = false,')
        # Normalmodus (Schrott bleibt liegen); der Raeummodus oeffnet absichtlich alles.
        assert 'CLEAR_UNTIL_FLOOR = false,' in script
        # 29.11.: synthetische Etage 1 - die Etage-1-4-Truhensperre hier aus (eigener Test unten).
        script = script.replace('CHEST_SKIP_UNTIL_FLOOR = 4,', 'CHEST_SKIP_UNTIL_FLOOR = false,')
        with tempfile.TemporaryDirectory() as td:
            script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", 'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
            with chdir(LUA):
                state = self.lua.eval("function(s) return assert(load(s,'main'))() end")(script+'\nreturn state')
        self.assertEqual(self.b[0x1E733], 3)
        self.assertEqual(state.loot.points, 190)
        self.assertTrue(state.loot.credited[0])
        self.assertTrue(state.loot.credited[1])
        self.assertIsNone(state.loot.credited[2])
        self.assertTrue(state.goal_complete)
        # 17.11.: Ergebnis fuer Monitor/Uebersicht (ohne Dateien, da RUN_RECORD aus).
        self.assertEqual(state.final.reason, 'Ziel erreicht')
        self.assertTrue(state.final.success)
        self.assertNotEqual((self.b[0x6BA], self.b[0x6E2]), (15, 11))
        self.assertEqual(pad, {})


if __name__ == '__main__':
    unittest.main()


@unittest.skipUnless(LuaRuntime, 'lupa required')
class EarlyPhaseAndPickupTests(unittest.TestCase):
    """14.11.: Fruehphase und Truhen am Weg mit synthetischen Beobachtungen."""

    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.core = load((LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8'))
        self.loot = load((LUA/'lufia_loot.lua').read_text(encoding='utf-8'))
        self.values = load((LUA/'lufia_loot_values.lua').read_text(encoding='utf-8'))
        self.make = self.lua.eval('''function(floor, chests, routes, between)
            local o={phase='field_candidate',party_valid=true,chests_valid=true,floor_raw=floor+1,
                signature=1,x=0,y=0,loot_floor=floor,inventory={},chests={},party={
                {valid=true,hp=100,max_hp=100,status=0,id=0,spells={},equipment={}}}}
            local a={direct=50,x=0,y=0,signature=1,floor_raw=floor+1,chests={}}
            for i,c in ipairs(chests) do
                o.chests[i]={index=c[1],kind='item',id=c[2],valid=true,open=false,x=c[3],y=c[4],raw=c[2]}
                local r=routes[i]
                a.chests[c[1]]={steps=r[1],detour=r[2],on=0,enemies_on=0,enemies_near=0,near=0,
                    x=r[3],y=r[4],path={{dx=1,dy=0,name='Right'}}}
            end
            function a.steps_between(fx,fy,tx,ty) return between[fx..':'..fy..'>'..tx..':'..ty] end
            return o,a
        end''')

    def choose(self, floor, chests, routes, between=None):
        o, a = self.make(floor, self.lua.table_from([self.lua.table_from(c) for c in chests]),
                         self.lua.table_from([self.lua.table_from(r) for r in routes]),
                         self.lua.table_from(between or {}))
        memory = self.lua.table()
        return self.loot.choose(o, a, memory, self.values), memory

    def test_early_floor_accepts_long_detour_later_floor_does_not(self):
        (best, _), memory = self.choose(1, [[0, 0x48, 9, 0]], [[90, 200, 8, 0]])
        self.assertIsNotNone(best)
        self.assertIn('Fruehphase', memory.mode)
        (best, _), _ = self.choose(20, [[0, 0x48, 9, 0]], [[90, 200, 8, 0]])
        self.assertIsNone(best)

    def test_early_bonus_falls_by_five_per_floor(self):
        (b1, _), m1 = self.choose(1, [[0, 0x48, 9, 0]], [[10, 10, 8, 0]])
        (b3, _), m3 = self.choose(3, [[0, 0x48, 9, 0]], [[10, 10, 8, 0]])
        self.assertEqual((m1.early_bonus, m3.early_bonus), (100, 90))
        self.assertAlmostEqual(b1.score-b3.score, 10)
        (_, _), m21 = self.choose(21, [[0, 0x48, 9, 0]], [[10, 10, 8, 0]])
        self.assertEqual(m21.early_bonus, 0)

    def test_chest_on_the_way_is_opened_first(self):
        # Ziel: wertvolle Truhe 0 (30 Schritte). Truhe 1 liegt 5 Schritte entfernt und
        # nur 2 Schritte neben dem Weg: 5 + 27 - 30 = 2 Zusatzschritte.
        self.values.tour = False                  # alte Regel einzeln (28.11.: Tour eigene Tests)
        chests = [[0, 0x009, 30, 0], [1, 0x002, 5, 1]]
        routes = [[30, 0, 29, 0], [5, 4, 5, 0]]
        (best, _), memory = self.choose(1, chests, routes, {'5:0>29:0': 27})
        self.assertEqual(best.chest.index, 1)
        self.assertEqual((memory.pickup.via, memory.pickup.extra), (0, 2))

    def test_far_side_chest_is_not_a_pickup(self):
        self.values.tour = False
        chests = [[0, 0x009, 30, 0], [1, 0x002, 5, 1]]
        routes = [[30, 0, 29, 0], [5, 4, 5, 0]]
        (best, _), memory = self.choose(1, chests, routes, {'5:0>29:0': 40})
        self.assertEqual(best.chest.index, 0)
        self.assertIsNone(memory.pickup)

    def test_floor_1_to_4_skips_ordinary_chests_only(self):
        # 29.11. Nutzer + Community: Etage 1-4 nur Kram; blau und Todeswaffen weiter.
        self.values.skip_until_floor = 4
        (best, _), memory = self.choose(2, [[0, 0x48, 9, 0]], [[10, 10, 8, 0]])
        self.assertIsNone(best)
        self.assertEqual(memory.why[0], 'early_skip')
        (best, _), _ = self.choose(2, [[0, 0x07D, 9, 0]], [[10, 10, 8, 0]])
        self.assertIsNotNone(best)
        (best, _), _ = self.choose(5, [[0, 0x48, 9, 0]], [[10, 10, 8, 0]])
        self.assertIsNotNone(best)

    def test_floor_1_to_4_still_collects_rings(self):
        # 30.11. [Nutzer]: auf den ersten Etagen auch Ringe einsammeln.
        self.values.skip_until_floor = 4
        self.values.is_ring = lambda item_id: item_id == 0x48
        (best, _), memory = self.choose(2, [[0, 0x48, 9, 0]], [[10, 10, 8, 0]])
        self.assertIsNotNone(best)
        self.assertGreaterEqual(best.value, 40)

    def test_deadly_weapon_is_collected_despite_long_detour_on_late_floor(self):
        # 29.11. Nutzer: Todeswaffen/Fluchheiler "immer einsammeln" - Umweg 150 auf Etage 30.
        (best, _), _ = self.choose(30, [[0, 0x48, 9, 0]], [[150, 150, 8, 0]])
        self.assertIsNone(best)
        for wid in (0x045, 0x02C):
            (best, _), _ = self.choose(30, [[0, wid, 9, 0]], [[150, 150, 8, 0]])
            self.assertIsNotNone(best, hex(wid))

    def test_deadly_weapon_priority_only_until_owned(self):
        o = self.lua.eval("""function() return {inventory={},party={{valid=true,hp=100,max_hp=100,
            status=0,spells={},equipment={}}}} end""")()
        for wid in (0x045, 0x07D, 0x092):
            c = self.lua.table_from({'kind': 'item', 'id': wid, 'blue': False})
            self.assertGreaterEqual(self.loot.value(o, c, self.values), 240)
            self.assertTrue(self.loot.wanted_late(o, c, self.values))
        o.inventory[0x045] = 1
        c = self.lua.table_from({'kind': 'item', 'id': 0x045, 'blue': False})
        self.assertLess(self.loot.value(o, c, self.values), 240)

    def test_gotteshand_is_a_high_priority_chest(self):
        # 29.11. Nutzer: Gotteshand (0x2D, ROM-Wert 1) blockiert sonst ab Etage 20 Truhenplaetze.
        o = self.lua.eval("function() return {inventory={},party={{valid=true,hp=100,max_hp=100,status=0,spells={}}}} end")()
        c = self.lua.table_from({'kind': 'item', 'id': 0x2D, 'blue': False})
        self.assertGreaterEqual(self.loot.value(o, c, self.values), 250)
        self.assertTrue(self.loot.wanted_late(o, c, self.values))

    def test_checklist_go_mode_sheet(self):
        # 03.12. Nutzer + Go-Modus-Blatt: Dekarschwert + 2 weitere Teile (je Rolle einmal) + Todeswaffe.
        # Kapselstufe, Heil- und Belebezauber zaehlen nicht mehr.
        o = self.lua.eval("""function()
            return {inventory={},capsule={valid=true,form=1},
                party={{id=0,spells={},equipment={{id=0x054}}}}} end""")()
        done, st = self.loot.checklist(o, self.values)
        self.assertFalse(done)
        self.assertEqual(dict(st.items()), {'dekarschwert': True, 'todeswaffe': False, 'finisher': False})
        o.inventory[0x07D] = 1                  # Todesrute (Weg)
        o.inventory[0x16E] = 1                  # Krebsstein (Guy)
        o.inventory[0x174] = 1                  # Hydrastein: gleiche Rolle -> zaehlt nicht doppelt
        self.assertFalse(self.loot.checklist(o, self.values)[0])
        o.inventory[0x05B] = 1                  # Feuersaebel: Maxim 3x
        self.assertTrue(self.loot.checklist(o, self.values)[0])
        self.assertTrue(self.loot.collection_ready(o, self.values))
        o.inventory[0x05B] = 0
        o.party[1].spells = self.lua.table_from([0x14])   # Furie (Trick) zaehlt als Teil
        self.assertTrue(self.loot.checklist(o, self.values)[0])
        o.party[1].spells = self.lua.table_from([])
        o.inventory[0x02C] = 1                  # Fluchheiler + Todesrute = entfluchte Rute (Artea)
        self.assertTrue(self.loot.checklist(o, self.values)[0])

    def test_tour_takes_near_chest_first_when_both_are_visited(self):
        # 28.11. Rundtour: beide Truhen sind zulaessig -> 5 + 40 = 45 statt 30 + 40 = 70 Schritte.
        chests = [[0, 0x009, 30, 0], [1, 0x002, 5, 1]]
        routes = [[30, 0, 29, 0], [5, 4, 5, 0]]
        (best, _), memory = self.choose(1, chests, routes, {'5:0>29:0': 40, '29:0>5:0': 40})
        self.assertEqual(best.chest.index, 1)
        self.assertEqual((memory.tour.first, memory.tour.length, memory.tour.n), (1, 45, 2))

    def test_tour_never_overrides_a_valid_current_target(self):
        chests = [[0, 0x009, 30, 0], [1, 0x002, 5, 1]]
        routes = [[30, 0, 29, 0], [5, 4, 5, 0]]
        o, a = self.make(1, self.lua.table_from([self.lua.table_from(c) for c in chests]),
                         self.lua.table_from([self.lua.table_from(r) for r in routes]),
                         self.lua.table_from({'5:0>29:0': 40, '29:0>5:0': 40}))
        memory = self.lua.table()
        self.loot.choose(o, a, memory, self.values)
        memory.target = 0                        # schon unterwegs zu Truhe 0
        best, _ = self.loot.choose(o, a, memory, self.values)
        self.assertEqual(best.chest.index, 0)

    def test_chosen_target_ignores_enemy_on_later_way_to_stairs(self):
        # Lauf 001421, Etage 2: Gegner pendelte ueber den Rueckweg; Party unter 70 %.
        # 25.11.: in der Fruehphase gilt die 70-%-Regel nicht mehr; Hysterese hier fuer spaetere Etagen.
        self.values.early = None
        self.values.late_items = None
        o, a = self.make(2, self.lua.table_from([self.lua.table_from([1, 0x13, 20, 12])]),
                         self.lua.table_from([self.lua.table_from([11, 24, 20, 11])]), self.lua.table())
        o.party[1].hp = 60
        a.chests[1].enemies_on = 1
        a.chests[1].enemies_on_to = 0
        memory = self.lua.table()
        self.assertIsNone(self.loot.choose(o, a, memory, self.values)[0])
        memory = self.lua.table_from({'target': 1, 'moves': 0, 'floor': '3:1',
                                      'failed': self.lua.table(), 'credited': self.lua.table()})
        best, _ = self.loot.choose(o, a, memory, self.values)
        self.assertEqual(best.chest.index, 1)
        a.chests[1].enemies_on_to = 1  # Gegner auf dem Hinweg: weiterhin abgelehnt
        self.assertIsNone(self.loot.choose(o, a, memory, self.values)[0])


@unittest.skipUnless(LuaRuntime, "lupa required")
class CapsuleFoodLootTests(unittest.TestCase):
    """27.11. Nutzer: nach Etage 20 Ausruestung als Kapselfutter mitnehmen, solange sie Balken bringt."""

    def test_capsule_food_makes_late_equipment_wanted(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        loot = lua.eval('function(s) return assert(load(s))() end')((LUA/'lufia_loot.lua').read_text(encoding='utf-8'))
        check = lua.eval('''function(loot, food)
            local o={inventory={},party={}}
            local c={kind='item',id=0x60,blue=false}
            local v={late_items={},equipment_value=function() return 2 end,equipment_valuation={duplicate=2}}
            local before=loot.wanted_late(o,c,v)
            v.capsule_food=function(_,id) return food end
            return before,loot.wanted_late(o,c,v)
        end''')
        self.assertEqual(check(loot, True), (False, True))
        self.assertEqual(check(loot, False), (False, False))
