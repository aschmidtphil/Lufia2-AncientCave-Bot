"""RL bridge (18.11.): framing, rewards, collector, Lua bridge, episode runner, bot hook."""
import json
import shutil
import socket
import tempfile
import threading
import unittest
from pathlib import Path

from test_live_monitor import LUA, LuaRuntime, put16, synthetic
from training.bizhawk_bridge import FrameDecoder, ProtocolError, encode_message, listen, parse_lua_message
from training.episode_server import EpisodeCollector, serve
from training.event_rewards import EpisodeRewardTracker, RewardWeights


def party(*hp, max_hp=100):
    return {"party_valid": True,
            "party": [{"id": i, "hp": h, "max_hp": max_hp, "valid": True} for i, h in enumerate(hp)]}


class FramingTests(unittest.TestCase):
    def test_encode_matches_bizhawk_prefix(self):
        self.assertEqual(encode_message("OK"), b"2 OK")
        self.assertEqual(encode_message("ä"), b"2 \xc3\xa4")  # byte length, not characters

    def test_decoder_handles_split_and_joined_frames(self):
        d = FrameDecoder()
        self.assertEqual(d.feed(b"5 hel"), [])
        self.assertEqual(d.feed(b"lo3 abc1"), ["hello", "abc"])
        self.assertEqual(d.feed(b" x"), ["x"])

    def test_decoder_rejects_garbage(self):
        with self.assertRaises(ProtocolError):
            FrameDecoder().feed(b"x2 ab")
        with self.assertRaises(ProtocolError):
            FrameDecoder().feed(b"9999999999999")

    def test_protocol_version_checked(self):
        with self.assertRaises(ProtocolError):
            parse_lua_message('{"type":"hello","v":2}')


class RewardTests(unittest.TestCase):
    def tracker(self, **w):
        t = EpisodeRewardTracker(RewardWeights(**w))
        t.start({"type": "episode_start", "frame": 0, "obs": party(100, 100)})
        return t

    def test_requested_terms(self):
        t = self.tracker()
        r = t.event({"kind": "battle_end", "details": "attack;enemies=3>3", "floor": 1, "frame": 10,
                     "obs": party(50, 100)})
        self.assertAlmostEqual(r.terms["enemy_defeated"], 0.9)
        self.assertAlmostEqual(r.terms["hp_lost"], -1.25)  # 25 % party HP * -5
        r = t.event({"kind": "chest_opened", "details": "index=0;X;received=true;mask=1;blue=1",
                     "floor": 1, "frame": 20, "obs": party(50, 100)})
        self.assertEqual(r.terms, {"chest_opened": 1.0, "blue_chest": 3.0})
        r = t.event({"kind": "heal_use", "details": "", "floor": 1, "frame": 30, "obs": party(100, 100)})
        self.assertAlmostEqual(r.terms["healed"], 1.25)
        r = t.event({"kind": "floor_change", "details": "", "floor": 2, "frame": 40, "obs": party(100, 100)})
        self.assertEqual(r.terms["new_floor"], 10.0)

    def test_damage_then_heal_nets_zero(self):
        t = self.tracker()
        t.event({"kind": "battle_end", "details": "escape_input_cycles=1", "floor": 1, "obs": party(10, 40)})
        t.event({"kind": "heal_use", "details": "", "floor": 1, "obs": party(100, 100)})
        self.assertAlmostEqual(t.total, 0.0)

    def test_unverified_or_unsuccessful_chests_pay_nothing(self):
        t = self.tracker()
        r = t.event({"kind": "chest_opened", "details": "received=false;blue=1", "floor": 1})
        self.assertEqual(r.reward, 0)

    def test_implausible_enemy_count_falls_back_to_one(self):
        t = self.tracker()
        r = t.event({"kind": "battle_end", "details": "attack;enemies=200>200", "floor": 1})
        self.assertAlmostEqual(r.terms["enemy_defeated"], 0.3)
        self.assertEqual(t.counts["enemy_count_fallback"], 1)

    def test_enemy_count_uses_start_count_only(self):
        # DE 19.11.: 7E:15FE equals the start count at battle end; it is no remaining count.
        t = self.tracker()
        r = t.event({"kind": "battle_end", "details": "attack;enemies=4>4", "floor": 1})
        self.assertAlmostEqual(r.terms["enemy_defeated"], 1.2)
        self.assertNotIn("enemy_count_fallback", t.counts)

    def test_entrance_reset_is_not_healing(self):
        # Recorded 19.11.: stop_error arrives with the level-1 entrance party at full HP.
        t = self.tracker()
        t.event({"kind": "attack_cycle", "floor": 20, "obs": party(1, 10, max_hp=280)})
        r = t.event({"kind": "stop_error", "details": "Ausgang", "floor": 20, "obs": party(33, 38, max_hp=38)})
        self.assertNotIn("healed", r.terms)
        t2 = self.tracker()
        t2.event({"kind": "battle_end", "details": "escape", "floor": 3, "obs": party(5, 5, max_hp=280)})
        r = t2.event({"kind": "move", "floor": 3, "obs": party(38, 38, max_hp=38)})  # max HP dropped
        self.assertEqual(r.terms, {})

    def test_wipe_penalty_and_no_heal_after_wipe(self):
        t = self.tracker()
        r = t.event({"kind": "battle_end", "details": "attack;enemies=2>2", "floor": 1, "obs": party(0, 0)})
        self.assertNotIn("enemy_defeated", r.terms)  # nobody alive: no victory credit
        self.assertEqual(r.terms["member_down"], -4.0)
        end = t.end({"type": "episode_end", "wiped": True, "observed": 1, "obs": party(100, 100)})
        self.assertEqual(end.terms, {"death": -50.0})
        self.assertFalse(t.active)

    def test_heal_weight_above_damage_weight_rejected(self):
        with self.assertRaises(ValueError):
            RewardWeights(healed=6.0, hp_lost=-5.0)

    def test_event_before_start_rejected(self):
        with self.assertRaises(RuntimeError):
            EpisodeRewardTracker().event({"kind": "x"})


class CollectorTests(unittest.TestCase):
    def test_episode_files_and_stop(self):
        with tempfile.TemporaryDirectory() as td:
            logs = []
            c = EpisodeCollector(Path(td), episodes=1, log=logs.append)
            self.assertEqual(c.handle({"type": "hello"}), "OK")
            self.assertIsNone(c.handle({"type": "episode_start", "episode": 1, "layout": "A", "obs": party(100)}))
            c.handle({"type": "event", "kind": "floor_change", "floor": 2, "details": ""})
            self.assertEqual(c.handle({"type": "episode_end", "floor": 2, "observed": 2, "reason": "x"}), "STOP")
            self.assertTrue(c.finished)
            lines = (Path(td) / "episode_0001.jsonl").read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines), 3)
            self.assertEqual(json.loads(lines[1])["reward_terms"], {"new_floor": 10.0})
            csv_text = (Path(td) / "episoden.csv").read_text(encoding="utf-8")
            self.assertIn("episode,started,layout", csv_text)
            c.close()

    def test_socket_roundtrip(self):
        with tempfile.TemporaryDirectory() as td:
            c = EpisodeCollector(Path(td), episodes=1, log=lambda s: None)
            srv = listen("127.0.0.1", 0)
            port = srv.getsockname()[1]
            th = threading.Thread(target=serve, args=(c, srv), kwargs={"log": lambda s: None, "poll": 0.05})
            th.start()
            try:
                cli = socket.create_connection(("127.0.0.1", port), timeout=5)
                dec = FrameDecoder()

                def request(obj):
                    cli.sendall(encode_message(json.dumps(obj)))
                    out = []
                    while not out:
                        out = dec.feed(cli.recv(100))
                    return out[0]
                self.assertEqual(request({"type": "hello", "v": 1, "seq": 1}), "OK")
                cli.sendall(encode_message(json.dumps({"type": "episode_start", "v": 1, "seq": 2, "layout": "L"})))
                self.assertEqual(request({"type": "episode_end", "v": 1, "seq": 3, "observed": 1}), "STOP")
                cli.close()
            finally:
                th.join(5)
                srv.close()
            self.assertFalse(th.is_alive())
            self.assertEqual(c.done, 1)


class FakeComm:
    def __init__(self, replies=None, fail=False):
        self.sent, self.replies, self.fail = [], list(replies or []), fail

    def send(self, text):
        if self.fail:
            return -1
        self.sent.append(text)
        return len(text) + 3

    def response(self):
        return self.replies.pop(0) if self.replies else ""


@unittest.skipUnless(LuaRuntime, "lupa required")
class LuaBridgeTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.eval("function(s) return assert(load(s))() end")(
            (LUA / "lufia_rl_bridge.lua").read_text(encoding="utf-8"))

    def comm(self, fake):
        return self.lua.table_from({"socketServerSend": fake.send, "socketServerResponse": fake.response})

    def test_encode_is_valid_ascii_json(self):
        t = self.lua.eval('{a=1,b="x\\"y\\n\\228",c={1,2,3},d={},e=true,f=0.5}')
        text = self.m.encode(t)
        self.assertTrue(text.isascii())
        self.assertEqual(json.loads(text), {"a": 1, "b": 'x"y\nä', "c": [1, 2, 3], "d": {}, "e": True, "f": 0.5})

    def test_parse_reply(self):
        r = self.m.parse_reply("CONTINUE seed=5 note=a")
        self.assertEqual((r.cmd, r.args.seed, r.args.note), ("CONTINUE", 5, "a"))
        self.assertIsNone(self.m.parse_reply(""))

    def test_connect_send_request(self):
        fake = FakeComm(["OK", "STOP"])
        b = self.m.new(self.lua.table_from({"comm": self.comm(fake)}))
        self.assertTrue(b.connect())
        self.assertTrue(b.send(self.lua.table_from({"type": "event"})))
        self.assertEqual(b.request(self.lua.table_from({"type": "episode_end"})).cmd, "STOP")
        msgs = [json.loads(s) for s in fake.sent]
        self.assertEqual([m["seq"] for m in msgs], [1, 2, 3])
        self.assertTrue(all(m["v"] == 1 for m in msgs))

    def test_failure_disables_only_bridge(self):
        b = self.m.new(self.lua.table_from({"comm": self.comm(FakeComm(fail=True))}))
        self.assertFalse(b.connect())
        self.assertFalse(b.active)
        self.assertFalse(b.send(self.lua.table_from({"type": "event"})))
        b2 = self.m.new(self.lua.table_from({"comm": self.comm(FakeComm([]))}))
        self.assertFalse(b2.connect())
        self.assertEqual(b2.reason, "no_reply")


FAKE_BOT = """
local e=assert(rawget(_G,'LUFIA_EPISODE'))
FAKE_BOT_RUNS=(FAKE_BOT_RUNS or 0)+1
e.on_event('floor_start','script_start',1,1)
e.on_event('battle_end','attack;result_unverified;enemies=3>0',1,50)
e.on_event('chest_opened','index=0;X;received=true;points=1.0;mask=1;blue=1',1,60)
e.on_event('floor_change','2',2,100)
e.on_event('capsule_stats','reason=end;id=5;form=1;battles=3;dmg=30',2,110)
if FAKE_BOT_ERROR then error('Testfehler') end
e.final={floor=2,observed=2,reason='Gruppe besiegt (zurueck am Hoehleneingang)',success=false,battles=1,chests=1,seconds=5}
if PLACE_AT_EXIT then PLACE_AT_EXIT() end
"""


@unittest.skipUnless(LuaRuntime, "lupa required")
class EpisodeRunnerTests(unittest.TestCase):
    """Simulated entrance: three Up steps enter floor 1 (header raw 2), stale header before."""

    def run_runner(self, replies=None, fail=False, episodes=None, enter_after=3, loadslot_ok=True, exit_at=None, arrive_after=0,
                   endless=False, endless_state=None, bot_error=False, checkpoint=None, start_slot=None):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.td = tempfile.TemporaryDirectory()
        d = Path(self.td.name)
        for name in ["lufia_rl_bridge.lua", "lufia_monitor_core.lua"]:
            shutil.copy(LUA / name, d / name)
        runner = (LUA / "lufia_rl_episoden.lua").read_text(encoding="utf-8")
        if episodes is not None:
            runner = runner.replace("EPISODES=0,", f"EPISODES={episodes},")
        # 28.11. Endlos-Modus: Dateien nur im Testordner.
        self.endless_file = (d / "endlos.State").as_posix()
        runner = runner.replace("ENDLESS=true,", f"ENDLESS={'true' if endless else 'false'},")
        runner = runner.replace("ENDLESS_FILE=((os", f"ENDLESS_FILE=[[{self.endless_file}]] or ((os")
        # 28.11. Speicherstaende in der Tiefe: nur im Testordner.
        self.ckpt_prefix = (d / "Etage").as_posix()
        runner = runner.replace("CHECKPOINT_PREFIX=((os", f"CHECKPOINT_PREFIX=[[{self.ckpt_prefix}]] or ((os")
        if checkpoint:
            # 30.11.: Standard jetzt aus (Nutzer: ab Etage 1); die Funktion selbst bleibt geprueft.
            runner = runner.replace('CHECKPOINT_EVERY_OTHER=false,', 'CHECKPOINT_EVERY_OTHER=true,')
            fl, raw = checkpoint
            (d / f"Etage{fl}.State").write_text("x", encoding="utf-8")
            (d / f"Etage{fl}.State.txt").write_text(f"floor={fl}\nfloor_raw={raw}\n", encoding="utf-8")
        if start_slot:
            # 05.12. Start vom Schnellspeicher (LUFIA_START_SLOT)
            runner = runner.replace("START_SLOT=(os and", f"START_SLOT={start_slot} or (os and")
        runner = runner.replace("STATS_FILE='../Lufia_RAM_Lab/endlos_bilanz.csv',", "STATS_FILE='endlos_bilanz.csv',")
        self.stats_file = d / "endlos_bilanz.csv"
        if endless_state:
            (d / "endlos.State").write_text("x", encoding="utf-8")
            (d / "endlos.State.txt").write_text(endless_state, encoding="utf-8")
        (d / "lufia_rl_episoden.lua").write_text(runner, encoding="utf-8")
        (d / "lufia_ahnenhoehlen_bot_v1_7_9.lua").write_text(FAKE_BOT, encoding="utf-8")
        self.frames, self.loads, self.pad, self.held, self.steps = 0, 0, {}, 0, 0

        def entrance():
            b = synthetic()
            b[0x6BA], b[0x6E2] = 10, 20
            put16(b, 0x5AC, 0x100)
            b[0x1E696] = 2  # stale header from an earlier visit must not count as floor 1
            b[0x1E6AB], b[0x1E6AC], b[0x1E6A9], b[0x1E6AA] = 5, 5, 6, 6
            return b

        def loadslot(n):
            self.slot = n
            self.loads += 1
            self.b, self.held, self.steps = entrance(), 0, 0
            self.walking = False
            if start_slot and n == start_slot:
                # Schnellspeicher in der Hoehle: Etage 58 (Rohwert 59), Karte bereit
                put16(self.b, 0x5AC, 0x200)
                self.b[0x6BA], self.b[0x6E2] = 30, 40
                self.b[0x1E6AB], self.b[0x1E6AC], self.b[0x1E6A9], self.b[0x1E6AA] = 50, 60, 30, 40
                self.b[0x1E696] = 59
            return loadslot_ok

        self.b = entrance()

        self.walking, self.a_presses, self.prev_a = False, 0, False

        def place_at_exit():
            # 26.11.: nach der Niederlage auf dem Ausgangsteleporter (gleiche Karte wie Slot 9).
            self.b, self.held, self.steps = entrance(), 0, 0
            self.b[0x6BA], self.b[0x6E2] = exit_at
            self.walking = True
            if arrive_after:
                # 26.11. Nutzer: nach der Niederlage dauert es, bis man auf dem Teleporter steht.
                put16(self.b, 0x5AC, 0x200)
                self.arrive_at = self.frames+arrive_after

        def advance():
            self.frames += 1
            if self.frames > 200000:
                raise AssertionError("runaway runner")
            if self.walking and getattr(self, 'arrive_at', None):
                if self.frames >= self.arrive_at:
                    put16(self.b, 0x5AC, 0x100)
                    self.arrive_at = None
                elif any(self.pad.get(k) for k in ("Down", "Right", "Up", "Left", "A")):
                    raise AssertionError("input before arrival on the exit teleporter")
                return
            if self.walking:
                if self.pad.get("A") and not self.prev_a:
                    self.a_presses += 1
                self.prev_a = bool(self.pad.get("A"))
                for k, dx, dy in [("Down", 0, 1), ("Right", 1, 0), ("Up", 0, -1), ("Left", -1, 0)]:
                    if self.pad.get(k):
                        self.held += 1
                        if self.held >= 6:
                            self.held = 0
                            self.b[0x6BA] += dx
                            self.b[0x6E2] += dy
                            if (self.b[0x6BA], self.b[0x6E2]) == (10, 20):
                                self.walking = False
                        break
                else:
                    self.held = 0
                return
            if self.pad.get("Up"):
                self.held += 1
                if self.held >= 6:
                    self.held = 0
                    self.steps += 1
                    self.b[0x6E2] -= 1
                    if self.steps == enter_after:
                        put16(self.b, 0x5AC, 0x200)
                        self.b[0x6BA], self.b[0x6E2] = 30, 40
                        self.b[0x1E6AB], self.b[0x1E6AC], self.b[0x1E6A9], self.b[0x1E6AA] = 50, 60, 30, 40
                        self.b[0x1E696] = 2
            else:
                self.held = 0

        def set_pad(buttons, port):
            self.pad = dict(buttons.items())

        self.comm = FakeComm(replies, fail)
        self.logs = []
        g = self.lua.globals()
        g.memory = self.lua.table_from({"read_u8": lambda a, dom: self.b[a]})
        g.joypad = self.lua.table_from({"set": set_pad})
        g.emu = self.lua.table_from({"frameadvance": advance, "framecount": lambda: self.frames})
        self.saves, self.endless_loads = 0, 0

        def save(path):
            self.saves += 1
            self.saved_pos = (self.b[0x6BA], self.b[0x6E2])
            Path(path).write_text("state", encoding="utf-8")

        self.ckpt_loads = []

        def load(path):
            if "Etage" in str(path):
                # Speicherstand in der Tiefe: Etage geladen (Rohwert floor+1), Karte bereit
                self.ckpt_loads.append(str(path))
                self.b, self.held, self.steps = entrance(), 0, 0
                self.walking = False
                put16(self.b, 0x5AC, 0x200)
                self.b[0x6BA], self.b[0x6E2] = 30, 40
                self.b[0x1E6AB], self.b[0x1E6AC], self.b[0x1E6A9], self.b[0x1E6AA] = 50, 60, 30, 40
                self.b[0x1E696] = 41
                return
            # Endlos-Stand = Punkt vor dem Eingang wie Slot 9
            self.endless_loads += 1
            self.b, self.held, self.steps = entrance(), 0, 0
            self.walking = False

        g.savestate = self.lua.table_from({"loadslot": loadslot, "save": save, "load": load})
        if exit_at:
            g.PLACE_AT_EXIT = place_at_exit
        g.FAKE_BOT_ERROR = bot_error
        g.console = self.lua.table_from({"log": self.logs.append})
        g.comm = self.lua.table_from({"socketServerSend": self.comm.send,
                                      "socketServerResponse": self.comm.response})
        self.lua.execute(f"assert(loadfile([[{(d / 'lufia_rl_episoden.lua').as_posix()}]]))()")
        return [json.loads(s) for s in self.comm.sent]

    def tearDown(self):
        if hasattr(self, "td"):
            self.td.cleanup()

    def test_two_episodes_with_python_stop_and_rewards(self):
        msgs = self.run_runner(["OK", "CONTINUE", "STOP"])
        types = [m["type"] for m in msgs]
        self.assertEqual(types.count("episode_start"), 2)
        self.assertEqual(types.count("episode_end"), 2)
        self.assertEqual(self.loads, 2)
        self.assertEqual(self.slot, 9)
        self.assertEqual(self.lua.globals().FAKE_BOT_RUNS, 2)
        starts = [m for m in msgs if m["type"] == "episode_start"]
        self.assertEqual(starts[0]["entry"]["steps"], 3)  # stale header ignored until the map change
        self.assertTrue(starts[0]["entry"]["transition"])
        self.assertTrue(all(len(s["entry"]["pauses"]) == 3 for s in starts))  # start + 2 between steps
        end = [m for m in msgs if m["type"] == "episode_end"][0]
        self.assertTrue(end["wiped"])
        self.assertIn("party", msgs[2]["obs"])  # events carry observations
        with tempfile.TemporaryDirectory() as td:
            c = EpisodeCollector(Path(td), log=lambda s: None)
            for m in msgs:
                c.handle(m)
            self.assertEqual(c.done, 2)
            terms = json.loads(c.summaries[0]["terms"])
            self.assertEqual(terms, {"blue_chest": 3.0, "chest_opened": 1.0, "death": -50.0,
                                     "enemy_defeated": 0.9, "new_floor": 10.0})
            c.close()

    def test_chain_walks_back_after_wipe_instead_of_loading(self):
        # 27.11. Nutzer/DE-Test: Teleporter -> 5 Unten, hinwenden, 3 A, 5 Unten, 10 Rechts, 3 Oben, 3 A,
        # 4 Oben = Slot-9-Punkt. Im Simulator bewegt der Hinwende-Druck (8 Frames) einen Schritt: netto +10/+4.
        msgs = self.run_runner(fail=True, episodes=4, exit_at=(0, 16))
        self.assertEqual(self.lua.globals().FAKE_BOT_RUNS, 4)
        self.assertEqual(self.loads, 2)                 # Serie 1-3 zu Fuss, Lauf 4 neue Serie mit Slot 9
        self.assertEqual(self.a_presses, 2*6)           # zwei Rueckwege a 6 A
        self.assertEqual(sum('Rueckweg zum Eingang gelungen' in s for s in self.logs), 2)
        self.assertTrue(any('Serie Lauf 3/3 (zu Fuss)' in s for s in self.logs), self.logs)

    def test_chain_waits_until_party_stands_on_exit_teleporter(self):
        self.run_runner(fail=True, episodes=2, exit_at=(0, 16), arrive_after=1500)
        self.assertEqual(self.loads, 1)
        self.assertTrue(any('Rueckweg zum Eingang gelungen' in s for s in self.logs), self.logs)

    def test_chain_falls_back_to_slot_when_walk_ends_elsewhere(self):
        msgs = self.run_runner(fail=True, episodes=2, exit_at=(1, 16))   # Ziel waere (11,20)
        self.assertEqual(self.loads, 2)
        self.assertTrue(any('Rueckweg nicht bestaetigt' in s for s in self.logs), self.logs)

    def test_endless_saves_after_complete_run_and_loads_it_instead_of_slot_9(self):
        # 28.11. Nutzer: nach komplettem Lauf am Ausgangspunkt speichern, kuenftig immer diesen Stand laden.
        msgs = self.run_runner(fail=True, episodes=4, exit_at=(0, 16), endless=True)
        self.assertEqual(self.loads, 1)                      # nur der allererste Start mit Slot 9
        self.assertEqual(self.saves, 3)                      # nach Lauf 1-3 (Lauf 4 = letzter, kein Rueckweg)
        self.assertEqual(self.saved_pos, (10, 20))           # gespeichert am Slot-9-Punkt
        self.assertTrue(any('Serie Lauf 4/endlos (zu Fuss)' in s for s in self.logs), self.logs)
        meta = Path(self.endless_file + '.txt').read_text(encoding='utf-8')
        self.assertIn('generation=3', meta)
        rows = self.stats_file.read_text(encoding='utf-8').splitlines()
        self.assertTrue(rows[0].startswith('sitzung;episode;serie;quelle;generation;status'))
        self.assertEqual(len(rows), 5)
        self.assertEqual([r.split(';')[5] for r in rows[1:]], ['gezaehlt'] * 4)
        self.assertEqual(rows[2].split(';')[3], 'zu_fuss')

    def test_endless_state_is_loaded_on_next_start(self):
        state = 'generation=7\nmap=256\nx=10\ny=20\nsaved=x\n'
        self.run_runner(fail=True, episodes=1, exit_at=(0, 16), endless=True, endless_state=state)
        self.assertEqual(self.loads, 0)
        self.assertEqual(self.endless_loads, 1)
        self.assertTrue(any('(Endlos-Stand 7)' in s for s in self.logs), self.logs)
        row = self.stats_file.read_text(encoding='utf-8').splitlines()[1].split(';')
        self.assertEqual((row[3], row[4]), ('endlos', '7'))

    def test_endless_state_at_wrong_place_falls_back_to_slot_9(self):
        state = 'generation=2\nmap=256\nx=11\ny=20\nsaved=x\n'
        self.run_runner(fail=True, episodes=1, exit_at=(0, 16), endless=True, endless_state=state)
        self.assertEqual(self.loads, 1)
        self.assertTrue(any('Endlos-Stand passt nicht' in s for s in self.logs), self.logs)

    def test_bot_error_run_is_marked_discarded_and_reloaded(self):
        # 28.11.: Bot-Fehler -> neu laden; Bilanz dieses Laufs nicht mitzaehlen.
        self.run_runner(fail=True, episodes=2, endless=True, bot_error=True)
        rows = [r.split(';') for r in self.stats_file.read_text(encoding='utf-8').splitlines()[1:]]
        self.assertEqual([r[5] for r in rows], ['verworfen', 'verworfen'])
        self.assertEqual(self.saves, 0)
        self.assertIn('id=5,form=1,battles=3,dmg=30', rows[0][11])   # ; ist CSV-Trenner

    def test_every_second_run_starts_from_deepest_checkpoint(self):
        # 28.11. Nutzer: ab Etage 40 alle 10 speichern, jeder zweite Lauf von dort, unbegrenzt.
        self.run_runner(fail=True, episodes=4, checkpoint=(40, 41))
        self.assertEqual(len(self.ckpt_loads), 2)            # Laeufe 2 und 4
        self.assertTrue(all(p.endswith('Etage40.State') for p in self.ckpt_loads))
        self.assertTrue(any('(Speicherstand etage40)' in s for s in self.logs), self.logs)
        rows = [r.split(';') for r in self.stats_file.read_text(encoding='utf-8').splitlines()[1:]]
        self.assertEqual([r[3] for r in rows], ['slot9', 'etage40', 'slot9', 'etage40'])

    def test_quick_slot_start_loads_slot_each_run_without_walking_back(self):
        # 05.12. Nutzer: "F1-Slot laden und bis Etage 99" - jeder Lauf laedt Slot 1, kein Rueckweg nach Niederlage.
        self.run_runner(fail=True, episodes=3, exit_at=(4, 2), start_slot=1)
        self.assertEqual(self.loads, 3)
        self.assertEqual(self.slot, 1)
        self.assertEqual(self.a_presses, 0)                 # kein Rueckweg (keine Gespraeche am Eingang)
        self.assertTrue(any('(Schnellspeicher slot1)' in s for s in self.logs), self.logs)
        rows = [r.split(';') for r in self.stats_file.read_text(encoding='utf-8').splitlines()[1:]]
        self.assertEqual([r[3] for r in rows], ['slot1'] * 3)
        self.assertEqual([r[5] for r in rows], ['gezaehlt'] * 3)

    def test_without_checkpoint_every_run_starts_normally(self):
        self.run_runner(fail=True, episodes=2)
        self.assertEqual(self.ckpt_loads, [])
        self.assertEqual(self.loads, 2)

    def test_runs_without_python(self):
        msgs = self.run_runner(fail=True, episodes=2)
        self.assertEqual(msgs, [])
        self.assertEqual(self.lua.globals().FAKE_BOT_RUNS, 2)
        self.assertTrue(any("Weiter ohne Python" in s for s in self.logs))

    def test_entry_faults_stop_after_limit(self):
        msgs = self.run_runner(["OK"], enter_after=99)
        self.assertEqual(self.loads, 3)
        self.assertIsNone(self.lua.globals().FAKE_BOT_RUNS)
        self.assertEqual([m["type"] for m in msgs[1:]], ["entry_fault"] * 3)


@unittest.skipUnless(LuaRuntime, "lupa required")
class BotEpisodeHookTests(unittest.TestCase):
    """Real bot in episode mode: events reach the runner, final result is exported."""

    def test_hook_events_blue_flag_and_final(self):
        from test_loot import LootTests
        case = LootTests("test_new_bot_collects_useful_chests_on_target_floor_and_leaves_junk")
        case.setUp()
        events = []
        ep = case.lua.table_from({})
        ep.on_event = lambda kind, details, floor, frame: events.append((kind, details, floor))
        case.lua.globals().LUFIA_EPISODE = ep
        case.test_new_bot_collects_useful_chests_on_target_floor_and_leaves_junk()
        kinds = [k for k, _, _ in events]
        self.assertIn("success", kinds)  # floor_start only exists with RUN_RECORD (off here)
        self.assertTrue(all(floor == 1 for _, _, floor in events))
        chests = [d for k, d, _ in events if k == "chest_opened"]
        self.assertEqual(len(chests), 2)
        self.assertTrue(all(d.endswith(";blue=0") for d in chests))
        self.assertEqual(ep.final.reason, "Ziel erreicht")
        self.assertIsNotNone(ep.cleanup)


if __name__ == "__main__":
    unittest.main()


@unittest.skipUnless(LuaRuntime, "lupa required")
class BotPerfAndScarcityTests(unittest.TestCase):
    """19.11.: perf_floor timing and the 'no healing left -> straight to the stairs' rule."""

    def run_scene(self, hp, spell=None, mp=0, memory_text=None, scene=None, inventory=None, prepare=None, rush=False,
                  legacy_guards=False):
        from contextlib import chdir
        from test_loot import LootTests
        case = LootTests("test_new_bot_collects_useful_chests_on_target_floor_and_leaves_junk")
        case.setUp()
        b = case.b
        put16(b, 0xBBE, hp)  # max HP 60 (synthetic), no potions, no spells
        if spell is not None:
            b[0xBAD+0x96] = spell
            put16(b, 0xBAD+0x13, mp)
            put16(b, 0xBAD+0x27, max(mp, 40))
        b[0x4000+97] = 0
        b[0x6BA], b[0x6E2] = 10, 11
        b[0x1E6A9], b[0x1E6AA] = 10, 11
        b[0x1E6AB], b[0x1E6AC] = 15, 11
        for slot, (item, qty) in enumerate(inventory or []):
            put16(b, 0xA8D+2*slot, (qty << 9) | item)
        scene = scene or [(12, 12, 0x801D), (14, 12, 0x48)]
        b[0x1E734] = len(scene)
        for i, (cx, cy, raw) in enumerate(scene):
            b[0x1E736+i], b[0x1E73E+i] = cx, cy
            put16(b, 0x1E746+2*i, raw)
            b[0x4000+cy*96+cx] = 2
        b[0x4000+2*96+3] = 0
        b[0x4000+11*96+10] = 1
        for x in range(6, 20):
            b[0x4000+10*96+x] = 0x30
        if prepare:
            prepare(b)
        pad = {}
        frames = [0]

        def set_pad(buttons, port):
            pad.clear()
            pad.update(dict(buttons.items()))

        def advance():
            frames[0] += 1
            if frames[0] > 3000:
                raise AssertionError("unbounded")
            for k, dx, dy in [("Right", 1, 0), ("Left", -1, 0), ("Down", 0, 1), ("Up", 0, -1)]:
                if pad.get(k):
                    x, y = b[0x6BA], b[0x6E2]
                    if (x+dx, y+dy) not in [(cx, cy) for cx, cy, _ in scene]:
                        b[0x4000+y*96+x] = 0
                        b[0x6BA], b[0x6E2] = x+dx, y+dy
                        b[0x4000+(y+dy)*96+x+dx] = 1
            if pad.get("A"):
                pos = (b[0x6BA], b[0x6E2])
                for i, (cx, cy, raw) in enumerate(scene):
                    if abs(pos[0]-cx)+abs(pos[1]-cy) == 1:
                        b[0x1E733] |= 1 << i
        lua = case.lua
        lua.globals().memory = lua.table_from({"read_u8": lambda a, d: b[a]})
        lua.globals().joypad = lua.table_from({"set": set_pad})
        lua.globals().emu = lua.table_from({"framecount": lambda: frames[0], "frameadvance": advance})
        lua.globals().console = lua.table_from({"log": lambda s: None})
        events = []
        ep = lua.table_from({})
        ep.on_event = lambda kind, details, floor, frame: events.append((kind, details))
        lua.globals().LUFIA_EPISODE = ep
        script = (LUA/"lufia_ahnenhoehlen_bot_v1_7_9.lua").read_text(encoding="utf-8")
        for a, c in ([("DISPLAY_OVERLAY = true,", "DISPLAY_OVERLAY = false,"), ("MAX_ACTIONS = 20000,", "MAX_ACTIONS = 12,"),
                     ("TARGET_FLOOR = 99,", "TARGET_FLOOR = 1,"), ("AUTO_EQUIP = true,", "AUTO_EQUIP = false,"),
                     ("LOOT_TARGET_FLOOR = false,", "LOOT_TARGET_FLOOR = true,"), ("AUTO_HEAL = true,", "AUTO_HEAL = false,"),
                     ("RUN_RECORD = true,", "RUN_RECORD = false,"), ("CLEAR_UNTIL_FLOOR = false,", "CLEAR_UNTIL_FLOOR = false,")]
                    + ([("LOW_RESOURCE_RUSH = false,", "LOW_RESOURCE_RUSH = true,")] if rush else [])
                    # 05.12.: Toedlich-/Zwei-Trupp-Wache gelten nur noch ohne VM-Ausweichen (VM_REPLACES_GUARDS).
                    + ([("VM_REPLACES_GUARDS = true,", "VM_REPLACES_GUARDS = false,")] if legacy_guards else [])):
            assert a in script, a
            script = script.replace(a, c)
        with tempfile.TemporaryDirectory() as td:
            script = script.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',", "RUN_ROOT = [["+Path(td).as_posix()+"/]],")
            # 05.12.: nie die Einstellungsdatei des Nutzers lesen (Test unabhaengig von Einstellungen.pyw).
            settings = "local path=SCRIPT_DIR..'einstellungen.txt'"
            assert settings in script
            script = script.replace(settings, "local path=[["+(Path(td)/'einstellungen.txt').as_posix()+"]]")
            if memory_text is not None:
                (Path(td)/"gegner_gefahr.txt").write_text(memory_text, encoding="utf-8")
            with chdir(LUA):
                state = lua.eval("function(s) return assert(load(s,'main'))() end")(script+"\nreturn state")
        return state, events, b

    def test_scarce_party_skips_chests(self):
        # 24.11.: Notmodus ist im Bot aus; hier gezielt eingeschaltet, um die Funktion zu pruefen.
        state, events, b = self.run_scene(hp=15, rush=True)  # 25 % HP, nothing to heal with
        self.assertIn(("low_resources", "on=1;hp=15/60;low=0.25"), events)
        self.assertEqual(b[0x1E733], 0)
        self.assertNotIn("chest_attempt", [k for k, _ in events])
        self.assertTrue(state.goal_complete)

    def test_danger_memory_marks_field_enemy(self):
        # Art 113: 3 Kaempfe, je Gegner 0.15 Gruppenschaden; Trupp aus zwei -> 0.30 >= 0.20.
        mem = ("113;3;0.45;0;3;0.2;0;60;Testgegner\n7;3;0.03;0;1;0.05;0;10;harmlos\n"
               "172;5;0.95;10;32;0.54;4;148;Gigatruhe\n")
        state, events, b = self.run_scene(hp=60, memory_text=mem)
        self.assertIsNotNone(state.blog)
        self.assertEqual(state.blog.memory[113].battles, 3)
        b[0x05FA+9] = 0x50                       # Feld-Slot 9 -> Trupp-Index 0
        b[0x1F756:0x1F756+6] = bytes([113, 113, 255, 255, 255, 255])
        loss, risky, deadly = state.enemy_danger(9)
        self.assertAlmostEqual(loss, 0.30, places=3)
        self.assertTrue(risky)
        self.assertFalse(deadly)                 # 0.30 < 0.45, keine Niederlagen
        b[0x1F756:0x1F756+6] = bytes([7, 255, 255, 255, 255, 255])
        loss, risky, deadly = state.enemy_danger(9)
        self.assertAlmostEqual(loss, 0.01, places=3)
        self.assertFalse(risky)
        self.assertFalse(deadly)
        # 22.11.: 4x Gigatruhe -> 0.76; schon eine allein ist toedlich (4 Niederlagen in 5 Kaempfen).
        b[0x1F756:0x1F756+6] = bytes([172, 172, 172, 172, 255, 255])
        loss, risky, deadly = state.enemy_danger(9)
        self.assertAlmostEqual(loss, 0.76, places=3)
        self.assertTrue(deadly)
        b[0x1F756:0x1F756+6] = bytes([172, 255, 255, 255, 255, 255])
        self.assertTrue(state.enemy_danger(9)[2])
        b[0x05FA+9] = 0x10                       # kein Gegnertrupp
        self.assertEqual(state.enemy_danger(9), (None, False))

    def test_deadly_group_next_to_path_is_not_walked_into(self):
        # 22.11.: toedlicher Trupp (Gigatruhe, 4 Niederlagen in 5 Kaempfen) neben dem Weg.
        mem = "172;5;0.95;10;32;0.54;4;148;Gigatruhe\n"

        def prepare(b):
            b[0x0622+9] = 0                        # Feld-Slot 9 aktiv
            b[0x06BA+9], b[0x06E2+9] = 11, 10      # neben (11,11), dem kuerzesten ersten Schritt
            b[0x05FA+9] = 0x50
            b[0x1F756:0x1F756+6] = bytes([172, 255, 255, 255, 255, 255])
        state, events, b = self.run_scene(hp=60, memory_text=mem, scene=[(12, 12, 0x801D)], prepare=prepare,
                                          legacy_guards=True)
        kinds = [k for k, _ in events]
        self.assertIn("deadly_avoid", kinds)
        self.assertNotIn("battle_start", kinds)
        # Maxim betritt kein Feld neben dem Trupp (11,10): (11,11), (10,10), (12,10), (11,9).
        self.assertNotIn((b[0x6BA], b[0x6E2]), [(11, 11), (10, 10), (12, 10), (11, 9)])

    def test_spawn_on_stairs_still_explores_the_floor(self):
        # 24.11. Nutzer: Start auf der Treppe -> nicht sofort wieder hinunter, erst Truhen.
        def prepare(b):
            b[0x6BA], b[0x6E2] = 15, 11            # Maxim steht auf der Treppe (15,11)
            b[0x1E6A9], b[0x1E6AA] = 15, 11
            b[0x4000+11*96+10] = 0                 # Figurenbit im Raster mitverschieben
            b[0x4000+11*96+15] = 1
        state, events, b = self.run_scene(hp=60, scene=[(12, 12, 0x801D)], prepare=prepare)
        kinds = [k for k, _ in events]
        self.assertIn("chest_attempt", kinds)
        self.assertNotIn("stair_retry_start", kinds[:kinds.index("chest_attempt")])

    def test_scarce_party_still_takes_safe_potion_chest(self):
        # Lauf 142606 Etage 11-13: die alte Knapp-Regel sperrte alle Truhen.
        _, events, b = self.run_scene(hp=15, scene=[(12, 12, 0x02)], rush=True)
        kinds = [k for k, _ in events]
        self.assertIn("low_resources", kinds)
        self.assertIn("chest_attempt", kinds)
        self.assertEqual(b[0x1E733], 1)

    def test_without_rush_battered_party_takes_potion_chest(self):
        # 24.11. Nutzer: Notmodus aus; angeschlagen holt der Bot Nachschub-Truhen.
        _, events, b = self.run_scene(hp=15, scene=[(12, 12, 0x02)])
        kinds = [k for k, _ in events]
        self.assertNotIn("low_resources", kinds)
        self.assertIn("chest_attempt", kinds)

    def test_scarce_only_in_real_emergencies(self):
        # Nutzer 19.11.: 60 % war zu streng (Lauf 142606: 59 % loeste aus).
        _, events, _ = self.run_scene(hp=30)                       # 50 %, keine Heilmittel
        self.assertNotIn("low_resources", [k for k, _ in events])
        _, events, _ = self.run_scene(hp=15, spell=0x19, mp=0, inventory=[(6, 1)])  # Strong + Hi-Magic
        self.assertNotIn("low_resources", [k for k, _ in events])

    def test_serum_is_no_healing_but_rally_is(self):
        _, events, _ = self.run_scene(hp=15, spell=0x1C, mp=20, rush=True)
        self.assertIn("low_resources", [k for k, _ in events])
        _, events, b = self.run_scene(hp=15, spell=0x1D, mp=20, rush=True)
        self.assertNotIn("low_resources", [k for k, _ in events])

    def test_healthy_party_still_loots_and_perf_is_logged(self):
        state, events, b = self.run_scene(hp=60)
        kinds = [k for k, _ in events]
        self.assertNotIn("low_resources", kinds)
        self.assertIn("chest_attempt", kinds)
        perf = [d for k, d in events if k == "perf_floor"]
        self.assertEqual(len(perf), 1)
        self.assertIn("reason=end", perf[0])
        self.assertIn("monitor=", perf[0])  # emulator time is ~0 in the fake and filtered
        self.assertIn("fps=", perf[0])
