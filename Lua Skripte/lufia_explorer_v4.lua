-- LUFIA II (Germany) - Ancient Cave Explorer v4
-- BizHawk / EmuHawk, SNES, Lua
-- No hidden map reading, no RAM writes. Only position/battle marker reads.
-- Stop all other controller scripts before starting.
-- F1 / quicksave slot 1 must be one step BEFORE entering the Ancient Cave.
-- IMPORTANT: This is a heuristic explorer, NOT reinforcement learning.
-- Chest opening is an interaction PROBE, not visual chest recognition.

local CFG = {
    slot = 1,
    entry_up_frames = 18,
    entry_wait_frames = 240,
    max_actions = 850,
    max_battle_frames = 4200,
    max_battles_per_run = 90,
    movement_frames = 11,
    release_frames = 5,
    interaction_wait_frames = 38,
    interaction_extra_confirm = true, -- try to close chest/item dialog
    max_interactions_per_tile_direction = 1,
    stuck_before_interact = 2,
    action_report_interval = 50,
    hard_failures_before_direction_penalty = 2,
    allow_restart = true,
    -- Safer default: stop on battle timeout rather than resetting silently.
    stop_on_battle_timeout = true,
    display_overlay = true,
}

local POS_X = 0x06BA
local POS_Y = 0x06E2
local BATTLE = 0x0A13
local DIRECTIONS = {
    {name='Up',dx=0,dy=-1},
    {name='Right',dx=1,dy=0},
    {name='Down',dx=0,dy=1},
    {name='Left',dx=-1,dy=0},
}

memory.usememorydomain('WRAM')
math.randomseed(os.time())

local state = {
  run=0, zone=1, actions=0, battles=0, wins=0, attempts=0,
  visits={}, walls={}, probes={}, unique=0, last_action='starting',
  prev_x=nil, prev_y=nil, battle_frames=0,
}

local function key(x,y) return tostring(x)..','..tostring(y) end
local function pos() return memory.read_u8(POS_X),memory.read_u8(POS_Y) end
local function in_battle() return memory.read_u8(BATTLE)==0xFF end
local function xy_string()
    local x,y=pos(); return '('..x..','..y..')'
end
local function log(msg) console.log('[Lufia v4] '..msg) end

local function render()
    if not CFG.display_overlay then return end
    local x,y=pos()
    gui.text(4,16,string.format('Lufia v4 | Run %d Zone %d',state.run,state.zone))
    gui.text(4,30,string.format('Pos %d,%d | tiles %d | steps %d',x,y,state.unique,state.actions))
    gui.text(4,44,string.format('Battles %d | battle flag %02X',state.battles,memory.read_u8(BATTLE)))
    gui.text(4,58,state.last_action)
end

-- Every call must advance exactly one emulated frame.
local function frame(buttons)
    joypad.set(buttons or {}, 1)
    render()
    emu.frameadvance()
end
local function idle(frames)
    for i=1,frames do frame({}) end
end
local function pressed(button, frames)
    for i=1,frames do frame({[button]=true}) end
end
local function pulse(button,held,release)
    pressed(button,held or 2)
    idle(release or 10)
end

local function new_zone(reason)
    state.zone=state.zone+1
    state.visits={}
    state.walls={}
    state.probes={}
    state.unique=0
    log('Possible map/zone change: '..reason..' -> zone '..state.zone)
end

local function remember(x,y)
    local k=key(x,y)
    if not state.visits[k] then
        state.visits[k]=0
        state.unique=state.unique+1
    end
    state.visits[k]=state.visits[k]+1
end

local function reset_run()
    state.run=state.run+1
    state.zone=1
    state.actions=0
    state.battles=0
    state.wins=0
    state.attempts=0
    state.visits={}
    state.walls={}
    state.probes={}
    state.unique=0
    state.prev_x=nil
    state.prev_y=nil
    state.last_action='Load state'
    assert(savestate.loadslot(CFG.slot), 'Could not load quicksave slot '..CFG.slot)
    idle(12)
    -- Entry from the one-step-before-cave save.
    pressed('Up',CFG.entry_up_frames)
    idle(CFG.entry_wait_frames)
    local x,y=pos()
    remember(x,y)
    state.prev_x=x; state.prev_y=y
    log(string.format('RUN %d started. position=%d,%d battle=%02X',state.run,x,y,memory.read_u8(BATTLE)))
end

local function direction_key(x,y,dir)
    return key(x,y)..':'..dir.name
end

-- Conservative interaction when repeated movement attempts appear blocked.
-- Can activate a chest, sign, switch, or nothing. We do not claim object detection.
local function interact_if_blocked(x,y,dir)
    local k=direction_key(x,y,dir)
    if (state.probes[k] or 0) >= CFG.max_interactions_per_tile_direction then return end
    state.probes[k]=(state.probes[k] or 0)+1
    state.last_action='Probe A facing '..dir.name
    -- Trying to step into a wall/chest also turns Maxim toward it.
    -- A confirms an interaction according to the Lufia II controls.
    pulse('A',2,CFG.interaction_wait_frames)
    if in_battle() then return end
    -- A second confirmation can dismiss the item-acquired message.
    -- It is optional, because we cannot yet read the dialog state.
    if CFG.interaction_extra_confirm then
        pulse('A',2,CFG.interaction_wait_frames)
        if in_battle() then return end
    end
    local nx,ny=pos()
    if math.abs(nx-x)+math.abs(ny-y)>6 then
        new_zone('interaction warp '..key(x,y)..' -> '..key(nx,ny))
    end
    log('Interact probe at '..key(x,y)..' facing '..dir.name..' (not confirmed chest)')
end

-- Battle: tap A repeatedly, with release frames so repeated inputs register.
-- No directional inputs, reducing the risk of selecting Maxim as a target.
-- NOTE: If menus/target choice block progress, this still needs game-specific logic.
local function battle_handler()
    state.battles=state.battles+1
    state.last_action='Battle: press A'
    log('Battle '..state.battles..' started at '..xy_string())
    idle(70) -- animation/menu setup
    local used=0
    local still=0
    while in_battle() and used < CFG.max_battle_frames do
        -- Each iteration can trigger one confirm. For Lufia II battle menus this is
        -- deliberately not a long held button (which may be ignored/repeated).
        pressed('A',2)
        idle(14)
        used=used+16
        still=still+1
        if still%30==0 then
            log('Battle continues, frames='..used..', 0A13='..string.format('%02X',memory.read_u8(BATTLE)))
        end
    end
    -- Allow battle fade-out to complete, but avoid pressing buttons blindly.
    idle(65)
    if in_battle() then
        log('BATTLE TIMEOUT: still in combat. stopped to avoid unintended actions.')
        if CFG.stop_on_battle_timeout then
            error('Battle timeout. Inspect combat screen and adjust attack controls.')
        end
        return false
    end
    state.wins=state.wins+1 -- label means observed battle end, not guaranteed victory
    state.last_action='Battle ended (outcome unknown)'
    log('Battle state ended after '..used..' frames (victory/escape/death not distinguished).')
    return true
end

local function choose_direction(x,y)
    local picks={}
    for _,d in ipairs(DIRECTIONS) do
        local dest=key(x+d.dx,y+d.dy)
        local dk=direction_key(x,y,d)
        local visit=state.visits[dest] or 0
        local blocks=state.walls[dk] or 0
        -- prefer new territory; avoid previously unproductive directions
        -- soft penalties; any direction remains possible to avoid trapping agent.
        local score=25/(1+visit*2) - 9*blocks + math.random()*5
        if blocks>=CFG.hard_failures_before_direction_penalty then score=score-14 end
        picks[#picks+1]={direction=d,score=score}
    end
    table.sort(picks,function(a,b) return a.score>b.score end)
    return picks[1].direction
end

local function move_and_observe(d)
    local x0,y0=pos()
    local dk=direction_key(x0,y0,d)
    state.last_action='Walk '..d.name
    -- sample position *each* frame so intermediates are not entirely lost
    local xprev,yprev=x0,y0
    for i=1,CFG.movement_frames do
        frame({[d.name]=true})
        if in_battle() then return 'battle' end
        local x,y=pos()
        local dist=math.abs(x-xprev)+math.abs(y-yprev)
        if dist>6 then
            new_zone('teleport '..key(xprev,yprev)..' -> '..key(x,y))
        end
        if dist>0 then remember(x,y) end
        xprev,yprev=x,y
    end
    for i=1,CFG.release_frames do
        frame({})
        if in_battle() then return 'battle' end
    end
    local x1,y1=pos()
    local delta=math.abs(x1-x0)+math.abs(y1-y0)
    if delta==0 then
        state.walls[dk]=(state.walls[dk] or 0)+1
        if state.walls[dk] >= CFG.stuck_before_interact then
            interact_if_blocked(x0,y0,d)
        end
        return 'blocked'
    end
    -- A large jump was treated as a new zone in per-frame sampling.
    -- Success is navigation; no guarantee it is a dungeon floor change.
    state.walls[dk]=nil
    return 'moved'
end

log('Explorer v4 loaded. Coordinates: 06BA/06E2; battle: 0A13=FF')
log('No chest identification yet: A probes facing suspected obstacles.')
log('Stop any other Lua controller scripts first.')

while true do
    reset_run()
    while state.actions < CFG.max_actions do
        if in_battle() then battle_handler() end
        local x,y=pos()
        remember(x,y)
        local dir=choose_direction(x,y)
        local result=move_and_observe(dir)
        state.actions=state.actions+1
        if result=='battle' or in_battle() then battle_handler() end
        if state.actions % CFG.action_report_interval==0 then
            log(string.format('run=%d actions=%d unique=%d battles=%d zone=%d pos=%s',
               state.run,state.actions,state.unique,state.battles,state.zone,xy_string()))
        end
        if state.battles>=CFG.max_battles_per_run then
            log('Battle cap reached; ending run to avoid unbounded grind.')
            break
        end
    end
    log(string.format('End run %d: actions=%d unique(last zone)=%d battles=%d zone=%d',
        state.run,state.actions,state.unique,state.battles,state.zone))
    if not CFG.allow_restart then break end
end
