"""29.11.: Erstschlag-Testraum - Laeufer mit simuliertem Emulator und Ersatz-Bot; Bot-Haken vorhanden."""
import pathlib
import tempfile
import unittest

from test_live_monitor import LUA, LuaRuntime

FAKE_BOT = r"""
local T=assert(rawget(_G,'LUFIA_TESTRAUM'))
local seq={1,3,2,1,1,3}
local i=0
while true do
    i=i+1
    T.contact({opening=seq[(i-1)%#seq+1],contact=0x7F,source=0,how='schritt',slot=9,pattern=0x1E,
        ids='18',steps=4,pre=';facing=p:4'})
end
"""


@unittest.skipUnless(LuaRuntime, 'lupa required')
class TestraumRunnerTests(unittest.TestCase):
    def run_runner(self, trials, states=('etage60', 'etage50')):
        td = tempfile.TemporaryDirectory()
        self.addCleanup(td.cleanup)
        d = pathlib.Path(td.name)
        (d/'lua').mkdir()
        (d/'lua'/'fake_bot.lua').write_text(FAKE_BOT, encoding='utf-8')
        for s in states:
            (d/f'{s}.State').write_bytes(b'STATE'+s.encode())
        src = (LUA/'lufia_erstschlag_testraum.lua').read_text(encoding='utf-8')
        src = src.replace("BOT_FILE='lufia_ahnenhoehlen_bot_v1_7_9.lua'", "BOT_FILE='fake_bot.lua'")
        src = src.replace("local STATE_DIR=HOME..'\\\\Desktop\\\\BizHawk\\\\SNES\\\\State\\\\'", f"local STATE_DIR='{d.as_posix()}/'")
        src = src.replace("'Lufia (Germany).Etage60.State'", "'etage60.State'").replace("'Lufia (Germany).Snes9x.QuickSave6.State'", "'etage50.State'")
        src = src.replace("'Lufia (Germany).Etage40.State'", "'etage40.State'")
        src = src.replace("or 120,", f"or {trials},")
        src = src.replace("pcall(os.execute,", "pcall(function() end,")
        src = src.replace("while true do\n    if gui", "while false do\n    if gui")
        (d/'Lufia_RAM_Lab'/'testraum'/'states').mkdir(parents=True)
        lua = LuaRuntime(unpack_returned_tuples=True)
        ram = bytearray(0x20000)
        ram[0x06BA], ram[0x06E2] = 10, 10
        for slot in range(8, 40):
            ram[0x0622+slot] = 4
        loads = []
        g = lua.globals()
        g.memory = lua.table_from({'read_u8': lambda a, dom: ram[a]})
        g.joypad = lua.table_from({'set': lambda b, p: None})
        g.emu = lua.table_from({'frameadvance': lambda: None})
        g.savestate = lua.table_from({'load': lambda p: loads.append(p)})
        g.console = lua.table_from({'log': lambda s: None})
        lua.execute("gui=nil")
        lua.eval("function(s,n) return assert(load(s,n))() end")(src, '@'+(d/'lua'/'testraum.lua').as_posix())
        out = d/'Lufia_RAM_Lab'/'testraum'
        return out, loads

    def test_runs_trials_scores_and_rotates_states(self):
        out, loads = self.run_runner(6)
        csvs = [p for p in out.glob('testraum_*.csv') if not p.name.endswith('_muster.csv')]
        self.assertEqual(len(csvs), 1)
        self.assertEqual(len(list(out.glob('testraum_*_muster.csv'))), 1)
        rows = csvs[0].read_text(encoding='utf-8').strip().splitlines()
        self.assertEqual(len(rows), 1+12)
        head = rows[0].split(';')
        first = dict(zip(head, rows[1].split(';')))
        self.assertEqual((first['eroeffnung'], first['punkte'], first['stand']), ('1', '4.80', 'etage60'))
        surprise = dict(zip(head, rows[3].split(';')))
        self.assertEqual(surprise['punkte'], '-10.20')
        self.assertEqual(dict(zip(head, rows[7].split(';')))['stand'], 'f6')
        # Jede Strategie kommt zuerst einmal dran.
        self.assertEqual({dict(zip(head, r.split(';')))['strategie'] for r in rows[1:5]}, {'lauern'})
        self.assertTrue(all('states/' in p for p in loads))
        summary = next(out.glob('testraum_*_bilanz.txt')).read_text(encoding='utf-8')
        self.assertIn('Versuche 12/12', summary)
        self.assertIn('7F>1', summary)

    def test_bot_hooks_present_and_inert_without_table(self):
        s = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
        self.assertIn("local TESTRAUM=rawget(_G,'LUFIA_TESTRAUM')", s)
        self.assertIn('if TESTRAUM then return testraum_contact() end', s)
        self.assertIn("contact=%02X;opening=%d;src=%d", s)
        # Ohne Testraum bleiben Speicherstaende an.
        self.assertIn('CFG.CHECKPOINT_FROM=false', s.split('if TESTRAUM then', 1)[1].split('end', 1)[0])


if __name__ == '__main__':
    unittest.main()
