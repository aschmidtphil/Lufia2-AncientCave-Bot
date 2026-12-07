"""29.11.2026: Formation (Menue Gruppe) und Todeswaffe in Arteas Waffenplatz."""
import unittest
from pathlib import Path

try:
    from lupa import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

LUA = Path(__file__).resolve().parents[1]/'Lua Skripte'


@unittest.skipUnless(LuaRuntime, 'lupa required')
class FormationPlanTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.m = self.lua.execute((LUA/'lufia_formation.lua').read_text(encoding='utf-8'))

    def plan(self, order):
        t = self.lua.table_from(order)
        want = self.m.desired(t)
        swaps, final = self.m.swaps(t, want)
        return list(want.values()), [tuple(s.values()) for s in swaps.values()], list(final.values())

    def test_user_example_maxim_dekar_guy_artea(self):
        # Nutzer: Maxim/Dekar oben, Guy/Artea unten -> zwei Taeusche -> Dekar, Guy, Maxim, Artea.
        want, swaps, final = self.plan([0, 5, 2, 3])
        self.assertEqual(want, [5, 2, 0, 3])
        self.assertEqual(swaps, [(0, 1), (1, 2)])
        self.assertEqual(final, want)

    def test_already_correct_needs_no_swap(self):
        self.assertEqual(self.plan([5, 2, 0, 3])[1], [])

    def test_other_member_keeps_remaining_place(self):
        # Selan (1) statt Guy: Dekar zuerst, Maxim, Artea; Selan haengt hinten an.
        want, swaps, final = self.plan([0, 1, 5, 3])
        self.assertEqual(want, [5, 0, 3, 1])
        self.assertEqual(final, want)


@unittest.skipUnless(LuaRuntime, 'lupa required')
class DeadlyWeaponPlanTests(unittest.TestCase):
    def run_plan(self, artea_weapon, cursed_current=False):
        lua = LuaRuntime(unpack_returned_tuples=True)
        m = lua.execute((LUA/'lufia_item_data.lua').read_text(encoding='utf-8'))
        return lua.eval('''function(m, cur, cursed)
            local items={[0x07D]={id=0x07D,slot=1,cursed=true,members=0xFF,stats={atp=0}},
                [0x080]={id=0x080,slot=1,cursed=cursed,members=0xFF,stats={atp=100}}}
            local function member(id,w) return {id=id,valid=true,equipment={{id=w},{id=0},{id=0},{id=0},{id=0},{id=0}}} end
            local o={party={member(5,0),member(2,0),member(0,0),member(3,cur)},inventory={[0x07D]=1}}
            return m.plan_team(items,o,{weights={atp=1}})
        end''')(m, artea_weapon, cursed_current)

    def test_deadly_rod_goes_to_artea_weapon_slot(self):
        plan = self.run_plan(0x080)
        self.assertEqual(len(plan), 1)
        self.assertEqual((plan[1].char_id, plan[1].slot, plan[1].to, plan[1]['from']),
                         (3, 1, 0x07D, 0x080))

    def test_deadly_sword_goes_to_maxim_in_parallel(self):
        # 01.12. [Nutzer]: so vielen wie moeglich eine Todeswaffe anlegen - Todesschwert an Maxim.
        lua = LuaRuntime(unpack_returned_tuples=True)
        m = lua.execute((LUA/'lufia_item_data.lua').read_text(encoding='utf-8'))
        plan = lua.eval('''function(m)
            local items={[0x07D]={id=0x07D,slot=1,cursed=true,members=0xFF,stats={atp=0}},
                [0x045]={id=0x045,slot=1,cursed=true,members=0xFF,stats={atp=20}},
                [0x080]={id=0x080,slot=1,cursed=false,members=0xFF,stats={atp=100}}}
            local function member(id,w) return {id=id,valid=true,equipment={{id=w},{id=0},{id=0},{id=0},{id=0},{id=0}}} end
            local o={party={member(5,0),member(2,0),member(0,0x080),member(3,0x080)},inventory={[0x07D]=1,[0x045]=1}}
            return m.plan_team(items,o,{weights={atp=1}})
        end''')(m)
        got = sorted((plan[k].char_id, plan[k].to) for k in range(1, len(plan)+1))
        self.assertEqual(got, [(0, 0x045), (3, 0x07D)])

    def test_not_swapped_over_cursed_weapon_or_existing_deadly(self):
        self.assertEqual(len(self.run_plan(0x080, True)), 0)
        self.assertEqual(len(self.run_plan(0x07D)), 0)


if __name__ == '__main__':
    unittest.main()
