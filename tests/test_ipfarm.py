"""IP-Farmen an 2 Rostdrachen (06.12.): Kampfzweig in der Menue-Simulation, Bot-Verdrahtung."""
import unittest

from test_live_monitor import LUA, LuaRuntime, put16
import test_battle_control as tbc

BOT = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')


@unittest.skipUnless(LuaRuntime, 'lupa required')
class IpFarmBattleTests(tbc.BattleControlTests):
    def farm(self, dragons=1, finishing=False):
        self.finished = []
        self.finishing = finishing
        self.set_enemies([161]*dragons)
        for k in range(4):
            self.b[tbc.PTRS[k]+0xBC] = 100
        self.farm_ctx(**(getattr(self, 'more', {})))

    def plans(self):
        return [d for k, d in self.events if k == 'battle_plan']

    # Gegenstandsmenue wie DE-Aufnahme 184722: Links+A -> Liste (Rad, Befehl 9, 0x12 = 2 x Platz), A -> Gruppenziel
    # (Modus 02, Cursor 0x26), A bestaetigt.
    def render(self):
        scr = getattr(self, 'screen', 'wheel')
        if scr in ('items', 'ptarget'):
            self.screen = 'wheel'
            super().render()
            self.screen = scr
        else:
            super().render()
        if scr == 'items':
            self.b[0x24], self.b[0x26], self.b[0x27] = 0xB6, 9, 0
            self.b[0x12] = 2*self.item_pos
        elif scr == 'ptarget':
            self.b[0x24], self.b[0x26], self.b[0x27] = 0x02, self.pcursor, 0

    def frame(self, pad):
        now = {k for k, v in dict(pad.items()).items() if v}
        new = now-self.held
        s = self.screen
        if s == 'wheel' and 'A' in new and 'Left' in now:
            self.held = now
            self.inputs.append((s, 'A+Left'))
            self.screen, self.item_pos = 'items', 0
            self.render()
            return
        if s in ('items', 'ptarget') and new:
            self.held = now
            for key in new:
                self.inputs.append((s, key))
                if s == 'items':
                    if key == 'Down':
                        self.item_pos += 1
                    elif key == 'Up':
                        self.item_pos = max(0, self.item_pos-1)
                    elif key == 'A':
                        self.used_slot = self.item_pos
                        self.screen, self.pcursor = 'ptarget', self.member
                else:
                    if key == 'Down':
                        self.pcursor = min(3, self.pcursor+1)
                    elif key == 'Up':
                        self.pcursor = max(0, self.pcursor-1)
                    elif key == 'A':
                        self.given = (self.used_slot, self.pcursor)
                        self.next_member()
            self.render()
            return
        if s in ('items', 'ptarget'):
            self.held = now
            self.render()
            return
        super().frame(pad)

    def bag(self, slot, item, qty):
        put16(self.b, 0x0A8D+2*slot, (qty << 9) | item)

    def farm_ctx(self, **more):
        def bag_slot(item):
            for i in range(96):
                w = int.from_bytes(self.b[0x0A8D+2*i:0x0A8F+2*i], 'little')
                if w % 512 == item and w >= 512:
                    return i
            return None
        extra = {'ipfarm': lambda: True,
                 'ipfarm_finishing': lambda: self.finishing or bool(self.finished),
                 'ipfarm_finish': lambda why: self.finished.append(why),
                 'bag_slot': bag_slot}
        extra.update(more)
        self.make(extra=extra)
        self.render()

    def test_two_dragons_alive_plain_attack(self):
        self.farm(dragons=2)
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertEqual(self.plans(), [])

    def test_last_dragon_everyone_blocks(self):
        self.farm()
        self.ctl.turn()
        self.assertTrue(self.plans() and 'kind=block' in self.plans()[-1] and 'ipfarm' in self.plans()[-1], self.events)

    def test_dekar_low_artea_casts_group_heal(self):
        put16(self.b, tbc.PTRS[1]+0x25, 600)   # Dekar max 600
        put16(self.b, tbc.PTRS[1]+0x11, 250)   # unter 300
        self.farm()
        self.to_artea()
        self.ctl.turn()
        self.assertTrue(self.plans() and 'kind=heal_all' in self.plans()[-1] and 'ipfarm' in self.plans()[-1], self.events)

    def test_dekar_above_300_is_not_healed_while_gauge_not_full(self):
        put16(self.b, tbc.PTRS[1]+0x25, 600)
        put16(self.b, tbc.PTRS[1]+0x11, 320)   # unter 55 %, aber ueber 300
        self.farm()
        self.to_artea()
        self.ctl.turn()
        self.assertTrue(self.plans() and 'kind=block' in self.plans()[-1], self.events)

    def deadly(self):
        put16(self.b, tbc.PTRS[0]+0x66, 0x045)   # Maxim Todesschwert
        put16(self.b, tbc.PTRS[3]+0x66, 0x092)   # Artea Hackebeil

    def test_round_one_two_dragons_only_artea_attacks_maxim_blocks(self):
        self.deadly()
        self.farm(dragons=2)
        self.ctl.turn()                           # Maxim (Runde 1)
        self.assertTrue(self.plans() and 'kind=block' in self.plans()[-1] and 'eroeffnung' in self.plans()[-1], self.events)

    def test_round_two_both_attack_on_floor_97_when_healthy(self):
        self.deadly()
        self.more = {'ipfarm_careful': lambda: False}
        self.farm(dragons=2)
        self.ctl.turn()                           # Runde 1: Maxim blockt
        self.member, self.screen = 0, 'wheel'
        self.b[0x1BE8] = 1; self.ctl.decide(self.ctl.at_wheel()[0], self.ctl.at_wheel()[1])   # Schrittwechsel
        self.render()
        self.events.clear()
        self.assertEqual(self.ctl.turn(), 'attack')

    def test_round_two_floor_98_maxim_keeps_blocking(self):
        self.deadly()
        self.more = {'ipfarm_careful': lambda: True}
        self.farm(dragons=2)
        self.ctl.turn()
        self.member, self.screen = 0, 'wheel'
        self.b[0x1BE8] = 1; self.ctl.decide(self.ctl.at_wheel()[0], self.ctl.at_wheel()[1])
        self.render()
        self.events.clear()
        self.ctl.turn()
        self.assertTrue(self.plans() and 'kind=block' in self.plans()[-1], self.events)

    def test_sirup_for_healer_without_mp(self):
        put16(self.b, tbc.PTRS[0]+0x11, 20)      # Maxim kritisch
        put16(self.b, tbc.PTRS[3]+0x13, 2)       # Artea ohne MP (kennt Valor)
        self.bag(0, 0x02, 3)
        self.bag(1, 0x09, 2)                     # Heilsirup Platz 1
        self.farm()
        self.member = 2                          # Guy ist dran
        self.render()
        self.assertEqual(self.ctl.turn(), 'acted')
        self.assertEqual(self.given, (1, 3))     # Platz 1 an Gruppenindex 3 (Artea)
        self.assertTrue(any(k == 'battle_action' and 'kind=item' in d for k, d in self.events), self.events)
        self.assertEqual(self.finished, [])

    def test_full_gauges_finish_dragon(self):
        self.farm()
        for k in range(4):
            self.b[tbc.PTRS[k]+0xBC] = 255
        self.render()
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertEqual(self.finished, ['anzeigen_voll'])

    def test_no_heal_mp_and_no_sirup_finishes(self):
        put16(self.b, tbc.PTRS[0]+0x11, 20)    # Maxim kritisch
        put16(self.b, tbc.PTRS[3]+0x13, 2)     # Artea ohne MP, kein Heilsirup
        self.farm()
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertEqual(self.finished, ['keine_heil_mp'])


for _name in dir(tbc.BattleControlTests):
    if _name.startswith('test_') and _name not in IpFarmBattleTests.__dict__:
        setattr(IpFarmBattleTests, _name, None)


class IpFarmBotTests(unittest.TestCase):
    def test_config(self):
        for key in ('IPFARM = true', 'IPFARM_FROM = 96', 'IPFARM_TO = 98', 'IPFARM_SPECIES = 161',
                    'IPFARM_GROUP = 2', 'IPFARM_DEKAR_HP = 300'):
            self.assertIn(key, BOT)

    def test_hunt_target_and_no_flee(self):
        self.assertIn('if ipf and IPF.group(e.ids) then', BOT)
        self.assertIn('cores[i].strict and (cores[i].ipfarm or farm_ready(o))', BOT)
        body = BOT[BOT.index('local function attack_combat()'):]
        self.assertLess(body.index('state.ipfarm={active=true,finishing=false}'), body.index('if CFG.FLEE_DEADLY'))

    def test_farm_target_only_from_behind_and_single_dragon_allowed(self):
        self.assertIn("h.ipfarm_target=cores[best.slot]~=nil and cores[best.slot].ipfarm or nil", BOT)
        self.assertIn("or (h and h.ipfarm_target and hunt_slot==h.target) or false", BOT)
        self.assertIn("#ids<(CFG.IPFARM_GROUP_MIN or CFG.IPFARM_GROUP)", BOT)
        self.assertIn('IPFARM_CAREFUL_FROM = 98', BOT)

    def test_gauges_saved_during_and_after_farming(self):
        self.assertIn('if state.ipfarm or state.ipfarm_done then return true end', BOT)
        self.assertIn('if dekar and dekar>=255 then state.ipfarm_done=true end', BOT)


if __name__ == '__main__':
    unittest.main()
