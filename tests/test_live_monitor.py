"""Offline safety/decoder tests; stdlib unittest + optional lupa Lua runtime.

No emulator or ROM required. Existing private WRAM captures are used when present.
Run: python -B -m unittest discover -s tests -v
"""
from pathlib import Path
import csv
from contextlib import chdir
import hashlib
import io
import importlib.util
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT / "Lua Skripte"
DEPS = next(ROOT.glob("Projekt*")) / "local_audit/python_deps"
if DEPS.is_dir():
    sys.path.insert(0, str(DEPS))
try:
    from lupa.lua54 import LuaRuntime
except ImportError:
    LuaRuntime = None


def put16(buf, addr, value):
    buf[addr:addr + 2] = value.to_bytes(2, "little")


def synthetic():
    b = bytearray(131072)
    b[0xA7A] = 1
    b[0xA7B] = 0
    put16(b, 0xA80, 0xBAD)
    b[0xBAD + 0xE] = 4
    put16(b, 0xBBE, 30)
    put16(b, 0xBD2, 60)
    b[0xBAD + 0x96:0xBAD + 0xBA] = b"\xff" * 36
    b[0x6BA], b[0x6E2] = 1, 1
    b[0x1E6AB], b[0x1E6AC] = 5, 1
    b[0x1E6A9], b[0x1E6AA] = 1, 1
    put16(b, 0x5AC, 0xF0)
    b[0x4000 + 97] = 1
    b[0x6A] = 0x83
    return b


@unittest.skipUnless(LuaRuntime, "lupa required for Lua execution")
class MonitorTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.core = self.load_lua(LUA / "lufia_monitor_core.lua")
        self.b = synthetic()
        self.frame = 0

    def read(self, a):
        self.assertGreaterEqual(a, 0)
        self.assertLess(a, len(self.b))
        return self.b[a]

    def load_lua(self, path):
        return self.lua.eval("function(s,p) return assert(load(s,'@'..p))() end")(
            path.read_text(encoding="utf-8-sig"), path.as_posix()
        )

    def decode(self):
        return self.core.decode(self.read)

    def battle(self):
        self.b[0xA13] = 255
        put16(self.b, 0xA6E, 0x1700)
        put16(self.b, 0x1711, 42)

    def new_monitor(self, output=None, ui=False):
        module = self.load_lua(LUA / "lufia_live_monitor.lua")
        args = {"read8": self.read, "frame": lambda: self.frame, "ui": ui}
        if output is not None:
            args["output_dir"] = str(output)
        return module.new(self.lua.table_from(args))

    def test_syntax_all_new_scripts(self):
        compile_lua = self.lua.eval("function(s,n) local f,e=load(s,n); assert(f,e); return true end")
        for p in LUA.glob("*monitor*.lua"):
            with self.subTest(p=p.name):
                self.assertTrue(compile_lua(p.read_text(encoding="utf-8-sig"), p.name))

    def test_reference_versions_preserved(self):
        expected = {
            "lufia_treppen_sprinter_v1_7.lua": "1545956e6083d464fc31952fb2ad6def39fbde0ad1cf735079fe7dbf4b870cb5",
            "lufia_treppen_sprinter_v1_7_3.lua": "8e577cf7e4a974d928b619af1687508c4da12aacf06bd4584f3f4a8d104366ed",
        }
        for name, digest in expected.items():
            self.assertEqual(hashlib.sha256((LUA / name).read_bytes()).hexdigest(), digest)

    def test_inventory_uses_id_and_sums_moved_slots(self):
        put16(self.b, 0xA8D + 20, (10 << 9) | 2)
        put16(self.b, 0xA8D + 190, (3 << 9) | 2)
        self.assertEqual(self.decode().inventory[2], 13)

    def test_blue_and_spell_flags_separated(self):
        blue = self.core.reward(0x4108)
        self.assertTrue(blue.blue)
        self.assertEqual(blue.id, 0x108)
        spell = self.core.reward(0x801D)
        self.assertEqual(spell.kind, "spell")
        self.assertEqual(spell.id, 0x1D)
        self.assertFalse(spell.blue)
        self.assertIn("Rally", spell.name)
        self.assertEqual(self.core.reward(0xC01E).id, 0x1E)

    def test_optional_catalogue_preserves_validated_german_names(self):
        count = self.core.load_catalog('"Bolt shield": ItemData(0x4108, X)\n"Valor": ItemData(0x801E, X)\n"New item": ItemData(0x0049, X)')
        self.assertEqual(count, 3)
        self.assertEqual(self.core.item_name(0x108), "Blitzschild")
        self.assertIn("New item", self.core.item_name(0x49))

    def test_chest_mask_not_tile_controls_open(self):
        self.b[0x1E734] = 1
        self.b[0x1E736], self.b[0x1E73E] = 3, 3
        self.b[0x1E733] = 1
        self.b[0x4000 + 3 * 96 + 3] = 3
        self.assertTrue(self.decode().chests[1].open)

    def test_invalid_chest_count_does_not_read_extra_entries(self):
        self.b[0x1E734] = 255
        o = self.decode()
        self.assertFalse(o.chests_valid)
        self.assertEqual(len(o.chests), 0)

    def test_invalid_party_pointer_rejected(self):
        put16(self.b, 0xA80, 0xFFFE)
        self.assertFalse(self.decode().party_valid)

    def test_no_spells_ff_is_empty(self):
        self.assertEqual(len(self.decode().party[1].spells), 0)

    def test_healing_spell_list_recognized(self):
        self.b[0xBAD + 0x96:0xBAD + 0x99] = bytes([0x19, 2, 0x1E])
        o = self.decode()
        self.assertEqual(list(o.party[1].healing_spells.values()), [0x19, 0x1E])

    def test_field_healing_requires_matching_flag_and_no_level_change(self):
        before=self.decode()
        put16(self.b,0xBBE,60)
        self.assertFalse(self.core.field_changes(before,self.decode()).hp_recovery)
        self.b[0x5B7]=2
        self.assertTrue(self.core.field_changes(before,self.decode()).hp_recovery)
        self.b[0xBAD+0xE]=5
        self.assertFalse(self.core.field_changes(before,self.decode()).hp_recovery)

    def test_dashboard_renders_with_fake_forms_api(self):
        calls = []
        def rec(name):
            def f(*a):
                calls.append((name, a))
                return len(calls)
            return f
        forms = {n: rec(n) for n in ('newform', 'pictureBox', 'button', 'label', 'clear', 'drawRectangle',
                                     'drawText', 'refresh', 'settext', 'destroy')}
        forms['createcolor'] = lambda r, g, b, a: (a << 24) | (r << 16) | (g << 8) | b
        self.lua.globals().forms = self.lua.table_from(forms)
        state = self.lua.table_from({'floor': 3, 'start_dungeon_floor': 18, 'battles': 7,
                                     'run_counts': self.lua.table_from({'chest_opened': 5}),
                                     'recent_events': self.lua.table_from([
                                         self.lua.table_from({'kind': 'chest_opened', 'details': 'index=1;Kraftwasser;received=true',
                                                              'floor': 3, 'time': 0}),
                                         self.lua.table_from({'kind': 'stop_no_path', 'details': 'x', 'floor': 3, 'time': 0})])})
        module = self.load_lua(LUA / "lufia_live_monitor.lua")
        monitor = module.new(self.lua.table_from({"read8": self.read, "frame": lambda: self.frame, "ui": True,
                                                  "context": lambda: state}))
        monitor.tick(True)
        texts = [str(a[3]) for n, a in calls if n == 'drawText']
        self.assertIn('Etage 20', texts)
        self.assertTrue(any('Truhen geoeffnet 5' in t for t in texts))
        self.assertTrue(any('KEIN WEG' in t for t in texts))
        self.assertTrue(any(n == 'refresh' for n, _ in calls))
        self.assertFalse(any('Dashboard-Fehler' in str(x) for x in monitor.notes.values()))
        self.assertTrue(any('Bestwert bisher: noch keiner' in t for t in texts))
        # 29.11.: Go-Modus-Feld mit Checkliste; keine Pause-/Snapshot-Knoepfe mehr.
        self.assertTrue(any('Go-Modus' in t for t in texts), texts)
        self.assertTrue(any(t.startswith('Checkliste ') for t in texts), texts)
        self.assertTrue(any('Todeswaffen:' in t and 'Fluchheiler:' in t for t in texts), texts)
        self.assertFalse(any(n == 'button' for n, _ in calls))
        # 17.11.: Bestwert im Kopf und Ergebnisbanner nach Laufende.
        calls.clear()
        state.best_floor = 15
        state.final = self.lua.table_from({'floor': 20, 'reason': 'Gruppe besiegt (zurueck am Hoehleneingang)',
                                           'success': False, 'record': True, 'previous_best': 15,
                                           'seconds': 3725, 'battles': 7, 'chests': 5})
        monitor.finish('Etage 20 - Gruppe besiegt')
        texts = [str(a[3]) for n, a in calls if n == 'drawText']
        self.assertIn('Erreichte Etage: 20', texts)
        self.assertIn('LAUF BEENDET', texts)
        self.assertIn('BEENDET', texts)
        self.assertTrue(any('NEUER BESTWERT' in t and 'vorher Etage 15' in t for t in texts))
        self.assertTrue(any('Dauer 1:02:05' in t for t in texts))
        self.lua.globals().forms = None

    def test_dashboard_battle_panel_shows_enemies_actor_and_danger(self):
        # 22.11.: fester Kampfbereich; Gegner mit KP, Gefahr aus dem Gedaechtnis, wer am Zug ist.
        calls = []
        def rec(name):
            def f(*a):
                calls.append((name, a))
                return len(calls)
            return f
        forms = {n: rec(n) for n in ('newform', 'pictureBox', 'button', 'label', 'clear', 'drawRectangle',
                                     'drawText', 'refresh', 'settext', 'destroy')}
        forms['createcolor'] = lambda r, g, b, a: (a << 24) | (r << 16) | (g << 8) | b
        self.lua.globals().forms = self.lua.table_from(forms)
        mem = self.lua.table_from({42: self.lua.table_from({'battles': 4, 'dmg': 0.8, 'wipes': 1})})
        state = self.lua.table_from({'floor': 3, 'blog': self.lua.table_from({'memory': mem}),
                                     'recent_events': self.lua.table_from([])})
        self.battle()
        q = 0x1700
        self.b[q+0x50] = 42
        put16(self.b, q+0x25, 84)
        self.b[0x1345] = 42
        self.b[0x1B8C:0x1B8F] = bytes([0x81, 0, 0])   # Gegner Platz 0 am Zug
        put16(self.b, 0xD5, 0x1B8C)
        module = self.load_lua(LUA / "lufia_live_monitor.lua")
        monitor = module.new(self.lua.table_from({"read8": self.read, "frame": lambda: self.frame, "ui": True,
                                                  "context": lambda: state}))
        monitor.tick(True)
        texts = [str(a[3]) for n, a in calls if n == 'drawText']
        self.assertFalse(any('Dashboard-Fehler' in str(x) for x in monitor.notes.values()), monitor.notes)
        self.assertIn('Kampf laeuft', texts)
        self.assertTrue(any('Am Zug: Gegner Platz 0' in t for t in texts), texts)
        self.assertTrue(any('Gefahr 20% je Gegner, 1/4 verloren' in t for t in texts), texts)
        self.assertTrue(any('42/84' in t for t in texts), texts)

    def test_dashboard_shows_capsule_wish(self):
        calls = []
        def rec(name):
            def f(*a):
                calls.append((name, a))
                return len(calls)
            return f
        forms = {n: rec(n) for n in ('newform', 'pictureBox', 'button', 'label', 'clear', 'drawRectangle',
                                     'drawText', 'refresh', 'settext', 'destroy')}
        forms['createcolor'] = lambda r, g, b, a: (a << 24) | (r << 16) | (g << 8) | b
        self.lua.globals().forms = self.lua.table_from(forms)
        names = self.lua.table_from({0x2A: 'Feuerball'})
        state = self.lua.table_from({'floor': 3, 'item_names_de': names, 'recent_events': self.lua.table_from([])})
        self.b[0x11A3] = 0
        put16(self.b, 0x11AD, 0x2A)
        self.b[0x11C2] = 7
        module = self.load_lua(LUA / "lufia_live_monitor.lua")
        monitor = module.new(self.lua.table_from({"read8": self.read, "frame": lambda: self.frame, "ui": True,
                                                  "context": lambda: state}))
        monitor.tick(True)
        texts = [str(a[3]) for n, a in calls if n == 'drawText']
        self.assertFalse(any('Dashboard-Fehler' in str(x) for x in monitor.notes.values()), monitor.notes)
        self.assertTrue(any('Kapsel moechte: Feuerball' in t and 'Leiste 7/32' in t for t in texts), texts)

    def test_recovery_auto_recorded_once(self):
        monitor=self.new_monitor();monitor.tick(True)
        self.b[0x5B7]=2;put16(self.b,0xBBE,60);self.frame=12
        monitor.tick(True);monitor.tick(True)
        self.assertEqual(len(monitor.marks),1)
        self.assertEqual(monitor.marks[1].x,1)

    def test_opened_chest_change_not_new_floor(self):
        self.b[0x1E734]=1;self.b[0x1E736]=3;self.b[0x1E73E]=3
        before=self.decode();self.b[0x1E733]=1
        self.assertEqual(self.core.field_changes(before,self.decode()).opened[1],0)
        self.b[0x1E696]+=1
        self.assertEqual(len(self.core.field_changes(before,self.decode()).opened),0)

    def test_alive_enemy_is_battle(self):
        self.battle()
        self.assertEqual(self.decode().phase, "battle")

    def test_hp_zero_alone_does_not_claim_victory(self):
        self.battle()
        put16(self.b, 0x1711, 0)
        self.assertEqual(self.decode().phase, "battle")

    def test_downed_enemy_without_finished_is_not_results(self):
        self.battle()
        self.b[0x170F] = 4
        self.assertEqual(self.decode().phase, "enemies_down_candidate")

    def test_finished_and_downed_is_victory_candidate(self):
        self.battle()
        self.b[0x170F], self.b[0x11E7] = 4, 0x80
        self.assertEqual(self.decode().phase, "victory_candidate")

    def test_result_zero_alone_not_victory(self):
        self.battle()
        self.b[0x11E7] = 0x80
        self.assertEqual(self.decode().phase, "battle")

    def test_empty_enemy_table_not_victory(self):
        self.b[0xA13], self.b[0x11E7] = 255, 0x80
        self.assertEqual(self.decode().phase, "battle")

    def test_results_need_flag_and_window_and_context(self):
        self.battle()
        self.b[0x562] = 0x80
        self.assertEqual(self.decode().phase, "battle")
        self.b[0x15F3:0x15F7] = bytes([3, 2, 26, 6])
        self.assertEqual(self.decode().phase, "results_candidate")
        self.b[0xA13] = 0
        self.assertNotEqual(self.decode().phase, "results_candidate")

    def test_escape_and_defeat_separate(self):
        self.battle()
        self.b[0x1F8A2] = 2
        self.assertEqual(self.decode().phase, "escape_candidate")
        self.b[0x1F8A2], self.b[0x11E7] = 1, 0x80
        self.assertEqual(self.decode().phase, "defeat_candidate")

    def test_stale_result_outside_battle_not_victory(self):
        self.b[0x11E7], self.b[0x1F8A2] = 0x80, 2
        self.assertEqual(self.decode().phase, "field_candidate")

    def test_edge_wall_actor_tiles_are_field_only_when_enabled(self):
        # 19.11. Session 171639 Etage 18: Maxim auf (31,27)=0x31 -> Phase unknown -> Pendeln.
        for v in (0x09, 0x19, 0x29, 0x31, 0x39):
            with self.subTest(tile=hex(v)):
                self.b[0x4000 + 97] = v
                self.core.edge_actor_tiles = None
                self.assertEqual(self.decode().phase, "unknown")   # alte Bots unveraendert
                self.core.edge_actor_tiles = True
                self.assertEqual(self.decode().phase, "field_candidate")
        self.core.edge_actor_tiles = None
        self.b[0x4000 + 97] = 0x30   # ohne Belegungsbit kein Actor-Feld
        self.assertEqual(self.decode().phase, "unknown")

    def test_invalid_enemy_pointer_not_victory(self):
        self.battle()
        put16(self.b, 0xA6E, 0xFFFF)
        self.b[0x11E7] = 0x80
        self.assertFalse(self.decode().enemy_records_valid)
        self.assertEqual(self.decode().phase, "battle")

    def test_menu_does_not_use_field_buffer(self):
        self.b[0x562] = 0x30
        self.b[0x6A] = 0x82
        o = self.decode()
        self.assertEqual(o.phase, "menu_candidate")
        self.assertIsNone(self.core.analyze_routes(o, lambda *a: True, self.lua.table()))

    def test_detour_includes_continuation_to_stairs(self):
        self.b[0x1E734] = 1
        self.b[0x1E736], self.b[0x1E73E] = 3, 3
        o = self.decode()
        def edge(x, y, nx, ny, d):
            return 1 <= nx <= 5 and 1 <= ny <= 3 and (nx, ny) != (3, 3)
        a = self.core.analyze_routes(o, edge, self.lua.table())
        self.assertEqual(a.direct, 4)
        self.assertEqual(a.chests[0].detour, 2)
        self.assertEqual(a.chests[0].steps, 3)

    def test_directed_edges_return_path_is_not_assumed_symmetric(self):
        self.b[0x1E734] = 1
        self.b[0x1E736], self.b[0x1E73E] = 3, 3
        edges = {((1, 1), (2, 1)), ((2, 1), (3, 1)), ((3, 1), (4, 1)),
                 ((4, 1), (5, 1)), ((2, 1), (2, 2)), ((2, 2), (3, 2))}
        a = self.core.analyze_routes(self.decode(), lambda x,y,nx,ny,d: ((x,y),(nx,ny)) in edges, self.lua.table())
        self.assertEqual(a.direct, 4)
        self.assertIsNone(a.chests[0])

    def test_no_detour_through_stair_trigger(self):
        self.b[0x1E734] = 1
        self.b[0x1E736], self.b[0x1E73E] = 7, 1
        a = self.core.analyze_routes(self.decode(), lambda x,y,nx,ny,d: ny == 1 and 1 <= nx <= 7, self.lua.table())
        self.assertIsNone(a.chests[0])

    def test_enemy_exposure_on_proposed_route(self):
        self.b[0x1E734] = 1
        self.b[0x1E736], self.b[0x1E73E] = 3, 3
        enemies = self.lua.table_from([self.lua.table_from({"x": 2, "y": 1})])
        a = self.core.analyze_routes(self.decode(), lambda x,y,nx,ny,d: 1 <= nx <= 5 and 1 <= ny <= 2, enemies)
        self.assertGreater(a.chests[0].on + a.chests[0].near, 0)

    def test_trace_marks_snapshots_and_no_overwrite(self):
        with tempfile.TemporaryDirectory() as td:
            first = self.new_monitor(td)
            first.tick(True)
            first.mark("EP-Screen")
            first.finish("test")
            original = {p.name: p.read_bytes() for p in Path(td).iterdir()}
            second = self.new_monitor(td)
            second.tick(True)
            second.finish("second")
            for name, data in original.items():
                self.assertEqual((Path(td) / name).read_bytes(), data)
            dumps = list(Path(td).glob("*_WRAM.bin"))
            self.assertEqual(len(dumps), 1)
            self.assertEqual(dumps[0].read_bytes(), bytes(self.b))
            trace = next(p for p in original if p.endswith("_trace.csv"))
            rows = list(csv.DictReader(io.StringIO(original[trace].decode())))
            self.assertTrue(any(r["kind"] == "user_mark" and r["details"] == "EP-Screen" for r in rows))
            self.assertTrue(all(None not in row for row in rows))

    def test_reverse_frame_counter_resets_stale_routes(self):
        monitor = self.new_monitor()
        self.frame = 100
        monitor.tick(True)
        monitor.plan=self.lua.table_from({"steps": 2})
        self.frame = 20
        monitor.tick(True)
        self.assertIsNone(monitor.plan)

    def test_missing_output_directory_does_not_crash(self):
        with tempfile.TemporaryDirectory() as td:
            monitor = self.new_monitor(Path(td) / "missing")
            self.assertTrue(monitor.logging_error)
            monitor.tick(True)
            monitor.mark("EP-Screen")
            monitor.finish("test")

    def test_ui_renders_without_controller_or_frameadvance(self):
        self.lua.execute("""
            forms={texts={}}; local counter=0
            local function control() counter=counter+1; return counter end
            forms.newform=control; forms.label=control; forms.textbox=control; forms.button=control
            forms.setproperty=function(...) end
            forms.settext=function(handle,text) forms.texts[handle]=text end
        """)
        monitor = self.new_monitor(ui=True)
        monitor.tick(True)
        texts = "\n".join(self.lua.globals().forms.texts.values())
        self.assertIn("Maxim", texts)
        self.assertIn("noch nicht kalibriert", texts)
        self.assertIn("NUR BEOBACHTEND", texts)
        monitor.finish("test")

    def test_new_bot_initializes_attack_repeat(self):
        text = (LUA / "lufia_treppen_sprinter_v1_7_3_monitor.lua").read_text(encoding="utf-8")
        preamble = text.split("local function overlay()", 1)[0] + "\nreturn state"
        state = self.lua.eval("function(s,p) return assert(load(s,'@'..p))() end")(
            preamble, (LUA / "lufia_treppen_sprinter_v1_7_3_monitor.lua").as_posix()
        )
        self.assertIsNotNone(state.attack_repeat)

    def test_bot_main_chunk_uses_bizhawk_working_directory(self):
        path=LUA / "lufia_treppen_sprinter_v1_7_3_monitor.lua"
        prefix=path.read_text(encoding="utf-8").split("local function overlay()",1)[0]
        with chdir(LUA):
            result=self.lua.eval("function(s) return assert(load(s,'main'))() end")(
                prefix+"\nreturn {root=CFG.RUN_ROOT,state=state}"
            )
        self.assertEqual(result.root,"./../Lufia_RAM_Lab/")
        self.assertIsNotNone(result.state.attack_repeat)

    def test_manual_main_chunk_loads_modules_and_closes(self):
        self.lua.execute("""
            forms={};local n=0
            local function control() n=n+1;return n end
            forms.newform=function(w,h,title,close) close_test_monitor=close;return control() end
            forms.label=control;forms.textbox=control;forms.button=control
            forms.setproperty=function(...) end;forms.settext=function(...) end
        """)
        def advance():
            self.frame+=1
            self.lua.globals().close_test_monitor()
        self.lua.globals().memory=self.lua.table_from({"read_u8":lambda a,d:self.read(a)})
        self.lua.globals().emu=self.lua.table_from({"framecount":lambda:self.frame,"frameadvance":advance})
        with tempfile.TemporaryDirectory() as td:
            text=(LUA/"lufia_live_monitor_manuell.lua").read_text(encoding="utf-8")
            text=text.replace("output_dir=folder..'../Lufia_RAM_Lab'","output_dir=[["+Path(td).as_posix()+"]]")
            with chdir(LUA):
                self.lua.eval("function(s) return assert(load(s,'main'))() end")(text)
            trace=next(Path(td).glob("*_trace.csv"))
            rows=list(csv.DictReader(io.StringIO(trace.read_text(encoding="utf-8"))))
            self.assertEqual(rows[-1]["details"],"Fenster geschlossen")
            self.assertEqual(self.frame,1)

    def test_first_floor_encounter_in_new_bot(self):
        path = LUA / "lufia_treppen_sprinter_v1_7_3_monitor.lua"
        prefix = path.read_text(encoding="utf-8").split("local function grass_cut", 1)[0]
        fragment = prefix + "\nreturn {state=state,remember=remember_encounter}"
        bot = self.lua.eval("function(s,p) return assert(load(s,'@'..p))() end")(fragment, path.as_posix())
        bot.state.last_move_attempt = self.lua.table_from({"x": 1, "y": 1, "tx": 2, "ty": 1, "dir": "Right"})
        bot.remember()
        self.assertEqual(bot.state.attack_repeat["97/Right"], 1)

    def test_trace_unicode_project_subdirectory(self):
        with tempfile.TemporaryDirectory(prefix="monitor_", dir=ROOT) as td:
            monitor = self.new_monitor(td)
            self.assertIsNone(monitor.logging_error)
            monitor.tick(True)
            monitor.finish("unicode path test")
            self.assertEqual(len(list(Path(td).glob("*_trace.csv"))), 1)

    def test_integrated_bot_start_and_cleanup_with_real_field_capture(self):
        captures = sorted((ROOT / "Lufia_RAM_Lab").glob("*WRAM_7E7F_full.bin"))
        if not captures:
            self.skipTest("private reference captures unavailable")
        self.b = bytearray(captures[0].read_bytes())
        pads = []
        def advance():
            self.frame += 1
        self.lua.globals().memory = self.lua.table_from({"read_u8": lambda a,d: self.read(a)})
        self.lua.globals().emu = self.lua.table_from({"framecount": lambda: self.frame, "frameadvance": advance})
        self.lua.globals().joypad = self.lua.table_from({"set": lambda pad,port: pads.append(dict(pad.items()))})
        self.lua.globals().console = self.lua.table_from({"log": lambda s: None})
        with tempfile.TemporaryDirectory() as td:
            text = (LUA / "lufia_treppen_sprinter_v1_7_3_monitor.lua").read_text(encoding="utf-8")
            text = text.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", "RUN_ROOT = [[" + Path(td).as_posix() + "/]],")
            text = text.replace("TARGET_FLOOR = 10,", "TARGET_FLOOR = 1,").replace("DISPLAY_OVERLAY = true,", "DISPLAY_OVERLAY = false,")
            # Model BizHawk: the entry is a string chunk named main, and CWD is
            # the script folder. This differs from dofile's @filename source.
            with chdir(LUA):
                self.lua.eval("function(s) return assert(load(s,'main'))() end")(text)
            self.assertGreater(self.frame, 0)
            self.assertEqual(pads[-1], {})
            traces = list(Path(td).glob("*_trace.csv"))
            self.assertEqual(len(traces), 1)
            rows = list(csv.DictReader(io.StringIO(traces[0].read_text(encoding="utf-8"))))
            self.assertEqual(rows[-1]["kind"], "monitor_end")
            self.assertEqual(rows[-1]["details"], "Bot beendet")

    def test_navigation_one_step_matches_reference(self):
        captures = sorted((ROOT / "Lufia_RAM_Lab").glob("*WRAM_7E7F_full.bin"))
        if not captures:
            self.skipTest("private reference captures unavailable")
        initial = captures[0].read_bytes()
        results = []
        for filename in ["lufia_treppen_sprinter_v1_7_3.lua", "lufia_treppen_sprinter_v1_7_3_monitor.lua", "lufia_treppen_sprinter_v1_7_4_monitor.lua", "lufia_treppen_sprinter_v1_7_5_monitor.lua", "lufia_treppen_sprinter_v1_7_6_monitor.lua", "lufia_treppen_sprinter_v1_7_7_monitor.lua"]:
            self.lua = LuaRuntime(unpack_returned_tuples=True)
            self.b = bytearray(initial)
            self.frame = 0
            pad = {}
            chosen = []
            def set_pad(buttons, port):
                nonlocal pad
                pad = dict(buttons.items())
                for name in ["Up", "Right", "Down", "Left"]:
                    if pad.get(name):
                        chosen.append(name)
            def advance():
                self.frame += 1
                for name, dx, dy in [("Up",0,-1),("Right",1,0),("Down",0,1),("Left",-1,0)]:
                    if pad.get(name):
                        x,y=self.b[0x6BA],self.b[0x6E2]
                        self.b[0x4000+y*96+x] = 0
                        self.b[0x6BA],self.b[0x6E2] = x+dx,y+dy
                        self.b[0x4000+(y+dy)*96+x+dx] = 1
            self.lua.globals().memory = self.lua.table_from({"read_u8": lambda a,d: self.read(a)})
            self.lua.globals().emu = self.lua.table_from({"framecount": lambda: self.frame, "frameadvance": advance})
            self.lua.globals().joypad = self.lua.table_from({"set": set_pad})
            self.lua.globals().console = self.lua.table_from({"log": lambda s: None})
            path = LUA / filename
            text = path.read_text(encoding="utf-8-sig")
            text = text.replace("AUTO_HEAL = true,", "AUTO_HEAL = false,")  # compare navigation alone
            text = text.replace("AUTO_LOOT = true,", "AUTO_LOOT = false,")
            text = text.replace("MAX_ACTIONS = 3500,", "MAX_ACTIONS = 1,").replace("RUN_RECORD = true,", "RUN_RECORD = false,").replace("DISPLAY_OVERLAY = true,", "DISPLAY_OVERLAY = false,")
            with tempfile.TemporaryDirectory() as td:
                text = text.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", "RUN_ROOT = [[" + Path(td).as_posix() + "/]],")
                self.lua.eval("function(s,p) return assert(load(s,'@'..p))() end")(text,path.as_posix())
            self.assertTrue(chosen)
            results.append((chosen, self.b[0x6BA], self.b[0x6E2], self.frame))
        self.assertEqual(results[0], results[1])
        self.assertEqual(results[0], results[2])
        self.assertEqual(results[0], results[3])
        self.assertEqual(results[0], results[4])
        self.assertEqual(results[0], results[5])

    def test_monitor_has_no_control_or_memory_write_calls(self):
        for name in ["lufia_monitor_core.lua", "lufia_live_monitor.lua"]:
            text = (LUA / name).read_text(encoding="utf-8")
            self.assertNotIn("emu.frameadvance(", text)
            self.assertNotIn("joypad.set(", text)
            self.assertNotIn("memory.write", text)

    def test_private_five_snapshot_regression(self):
        captures = sorted((ROOT / "Lufia_RAM_Lab").glob("*WRAM_7E7F_full.bin"))
        if len(captures) != 5:
            self.skipTest("private reference captures unavailable")
        for i, path in enumerate(captures):
            self.b = bytearray(path.read_bytes())
            o = self.decode()
            self.assertTrue(o.party_valid)
            by_id = {c.id: c for c in o.party.values()}
            self.assertEqual(by_id[0].hp, 62 if i == 4 else 33)
            self.assertEqual(by_id[0].max_hp, 62)
            self.assertEqual(o.inventory[2], 9 if i == 4 else 10)
            self.assertEqual(o.open_mask, [0, 1, 5, 5, 5][i])
            self.assertEqual(len(o.chests), 5)
            self.assertEqual(o.phase, "menu_candidate" if i >= 3 else "field_candidate")
            self.assertEqual(o.floor_raw, 6)
            self.assertEqual(by_id[0].mp, 20)  # consistency check, not German live validation
            self.assertEqual(len(by_id[0].spells), 0)


class TraceSummaryTests(unittest.TestCase):
    def test_manual_marks_and_missing_end_reported(self):
        path = ROOT / "Python Skripte/lufia_monitor_auswertung.py"
        spec = importlib.util.spec_from_file_location("trace_summary", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as td:
            trace = Path(td) / "trace.csv"
            trace.write_text("seq,frame,kind,details,phase\n1,10,user_mark,EP-Screen,results_candidate\n2,20,user_mark,Level-up,battle\n", encoding="utf-8")
            report = module.summarize(trace)
            self.assertTrue(report["manual_marks"][0]["candidate_matches_mark"])
            self.assertFalse(report["manual_marks"][1]["candidate_matches_mark"])
            self.assertFalse(report["ended_cleanly"])


if __name__ == "__main__":
    unittest.main()
