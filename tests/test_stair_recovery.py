"""Regression tests for staircase spawn, external movement and dialog waits."""
from contextlib import chdir
import csv
import io
from pathlib import Path
import tempfile
import unittest

from test_live_monitor import LUA, ROOT, LuaRuntime, synthetic


@unittest.skipUnless(LuaRuntime, "lupa required")
class StairRecoveryTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.helper=self.lua.eval("function(s) return assert(load(s))() end")(
            (LUA/'lufia_stair_retry.lua').read_text(encoding='utf-8'))

    def context(self, allowed=('Left',), mode='normal'):
        state={'x':8,'y':51,'sig':'old','ready':True,'moves':[],'events':[]}
        def move(d,gx,gy):
            state['moves'].append(d.name)
            if mode=='battle':return 'battle'
            if mode=='blocked':return 'blocked'
            if mode=='unexpected':state['x'],state['y']=12,54;return 'moved'
            if mode=='paused':return 'paused'
            if mode=='blocked_return' and len(state['moves'])==2:return 'blocked'
            state['x']+=d.dx;state['y']+=d.dy
            if mode=='changed':state['sig']='new'
            return 'moved'
        ctx=self.lua.table_from({
            'pos':lambda:(state['x'],state['y']),'stairs':lambda:(8,51),
            'signature':lambda:state['sig'],'ready':lambda:state['ready'],
            'record':lambda k,v:state['events'].append((k,v)),
            'can_leave':lambda x,y,nx,ny,d:d.name in allowed,'move':move})
        return ctx,state

    def test_left_and_return_preferred(self):
        ctx,s=self.context(('Left','Right','Down','Up'))
        self.assertEqual(self.helper.attempt(ctx),'returned')
        self.assertEqual(s['moves'],['Left','Right'])
        self.assertEqual((s['x'],s['y']),(8,51))

    def test_safe_alternative_if_left_not_allowed(self):
        ctx,s=self.context(('Down',))
        self.assertEqual(self.helper.attempt(ctx),'returned')
        self.assertEqual(s['moves'],['Down','Up'])

    def test_no_safe_neighbor_no_input(self):
        ctx,s=self.context(())
        self.assertEqual(self.helper.attempt(ctx),'no_safe_neighbor')
        self.assertEqual(s['moves'],[])

    def test_blocked_hardware_does_not_loop(self):
        ctx,s=self.context(('Left','Right','Down','Up'),'blocked')
        self.assertEqual(self.helper.attempt(ctx),'no_safe_neighbor')
        self.assertEqual(len(s['moves']),4)

    def test_battle_does_not_send_return_key(self):
        ctx,s=self.context(mode='battle')
        self.assertEqual(self.helper.attempt(ctx),'battle')
        self.assertEqual(s['moves'],['Left'])

    def test_dialog_does_not_send_return_key(self):
        ctx,s=self.context(mode='paused')
        self.assertEqual(self.helper.attempt(ctx),'paused')
        self.assertEqual(s['moves'],['Left'])

    def test_new_header_does_not_send_return_key(self):
        ctx,s=self.context(mode='changed')
        self.assertEqual(self.helper.attempt(ctx),'changed')
        self.assertEqual(s['moves'],['Left'])

    def test_unexpected_position_replans(self):
        ctx,s=self.context(mode='unexpected')
        self.assertEqual(self.helper.attempt(ctx),'replan')
        self.assertEqual(s['moves'],['Left'])

    def test_blocked_return_replans_instead_of_holding(self):
        ctx,s=self.context(mode='blocked_return')
        self.assertEqual(self.helper.attempt(ctx),'replan')
        self.assertEqual(s['moves'],['Left','Right'])

    def test_not_ready_no_input(self):
        ctx,s=self.context();s['ready']=False
        self.assertEqual(self.helper.attempt(ctx),'paused')
        self.assertEqual(s['moves'],[])

    def load_prefix(self,b,advance):
        path=LUA/'lufia_treppen_sprinter_v1_7_4_monitor.lua'
        text=path.read_text(encoding='utf-8').split('-- Read-only diagnostics reuse',1)[0]
        text=text.replace('DISPLAY_OVERLAY = true,','DISPLAY_OVERLAY = false,')
        self.lua.globals().memory=self.lua.table_from({'read_u8':lambda a,d:b[a]})
        self.lua.globals().emu=self.lua.table_from({'frameadvance':advance})
        self.lua.globals().joypad=self.lua.table_from({'set':lambda p,n:None})
        self.lua.globals().console=self.lua.table_from({'log':lambda s:None})
        return self.lua.eval("function(s) return assert(load(s,'main'))() end")(
            text+'\nreturn {wait=await_floor,resume=await_field_control}')

    def test_manual_move_cancels_old_stair_wait(self):
        b=synthetic();b[0x6BA],b[0x6E2]=8,51
        b[0x1E6AB],b[0x1E6AC]=8,51
        def advance():b[0x6BA],b[0x6E2]=10,54
        api=self.load_prefix(b,advance)
        self.assertEqual(api.wait('8,51/1,1',8,51,90),'replan')

    def test_dialog_is_not_treated_as_stair_timeout(self):
        b=synthetic();b[0x6BA],b[0x6E2]=8,51
        b[0x1E6AB],b[0x1E6AC]=8,51
        b[0x562],b[0x6A]=0x30,0x82
        api=self.load_prefix(b,lambda:None)
        self.assertEqual(api.wait('8,51/1,1',8,51,90),'paused')

    def test_real_failed_floor_retrigger_and_same_position_transition(self):
        self.run_recorded_stair_spawn('lufia_treppen_sprinter_v1_7_4_monitor.lua')

    def test_chest_fix_preserves_recorded_stair_recovery(self):
        self.run_recorded_stair_spawn('lufia_treppen_sprinter_v1_7_5_monitor.lua')

    def test_healing_version_preserves_recorded_stair_recovery(self):
        self.run_recorded_stair_spawn('lufia_treppen_sprinter_v1_7_6_monitor.lua')

    def test_loot_version_preserves_recorded_stair_recovery(self):
        self.run_recorded_stair_spawn('lufia_treppen_sprinter_v1_7_7_monitor.lua')

    def run_recorded_stair_spawn(self, filename):
        lab=ROOT/'Lufia_RAM_Lab'
        grid=lab/'run_20261108_225404_floor_04_field_grid.bin'
        captures=sorted(lab.glob('*WRAM_7E7F_full.bin'))
        if not grid.exists() or not captures:self.skipTest('private captures unavailable')
        b=bytearray(captures[0].read_bytes())
        b[0x4000:0x6000]=grid.read_bytes()
        b[0x1E6A0:0x1E7A0]=(lab/'run_20261108_225404_floor_04_cave_header.bin').read_bytes()
        b[0x5F0:0x7F0]=(lab/'run_20261108_225404_floor_04_actors.bin').read_bytes()
        b[0x1E696]=9
        frames=0;pad={};chosen=[];exited=False;transitioned=False
        def set_pad(p,n):
            nonlocal pad
            pad=dict(p.items())
        def advance():
            nonlocal frames,exited,transitioned
            frames+=1
            if frames>1400:raise RuntimeError('test exceeded bounded frame count')
            for name,dx,dy in [('Left',-1,0),('Right',1,0),('Down',0,1),('Up',0,-1)]:
                if pad.get(name):
                    chosen.append(name)
                    x,y=b[0x6BA],b[0x6E2]
                    value=b[0x4000+y*96+x]
                    b[0x4000+y*96+x]=value-1 if value in (1,0x11,0x21) else value
                    x,y=x+dx,y+dy;b[0x6BA],b[0x6E2]=x,y
                    b[0x4000+y*96+x]=1
                    if (x,y)!=(8,51):exited=True
                    elif exited and not transitioned:
                        # New floor keeps player coordinates: old >3 distance
                        # requirement would reject this valid header change.
                        b[0x1E6AB],b[0x1E6AC]=14,51
                        b[0x1E6A9],b[0x1E6AA]=8,51
                        b[0x4000+51*96+14]=0
                        b[0x1E696]=10;transitioned=True
        self.lua.globals().memory=self.lua.table_from({'read_u8':lambda a,d:b[a]})
        self.lua.globals().emu=self.lua.table_from({'framecount':lambda:frames,'frameadvance':advance})
        self.lua.globals().joypad=self.lua.table_from({'set':set_pad})
        self.lua.globals().console=self.lua.table_from({'log':lambda s:None})
        text=(LUA/filename).read_text(encoding='utf-8')
        text=text.replace('TARGET_FLOOR = 10,','TARGET_FLOOR = 2,').replace('DISPLAY_OVERLAY = true,','DISPLAY_OVERLAY = false,')
        with tempfile.TemporaryDirectory() as td:
            text=text.replace("RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',",'RUN_ROOT = [['+Path(td).as_posix()+'/]],')
            with chdir(LUA):self.lua.eval("function(s) return assert(load(s,'main'))() end")(text)
            self.assertTrue(transitioned)
            self.assertEqual(chosen,['Right','Left'])  # left is 0x30 wall in actual dump
            self.assertEqual(pad,{})
            p=next(Path(td).glob('run_*_events.csv'))
            rs=list(csv.DictReader(io.StringIO(p.read_text(encoding='utf-8'))))
            self.assertEqual(rs[-1]['kind'],'success')
            self.assertEqual(rs[-1]['details'],'observed_floor=2')
            self.assertFalse(any(r['kind']=='stop_error' for r in rs))


if __name__=='__main__':unittest.main()
