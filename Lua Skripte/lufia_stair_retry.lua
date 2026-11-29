-- Bounded staircase retrigger; injected IO permits offline tests.
-- This module never chooses a route or advances frames by itself.
local M={}
local dirs={
    {name='Left',dx=-1,dy=0,back='Right'},
    {name='Right',dx=1,dy=0,back='Left'},
    {name='Down',dx=0,dy=1,back='Up'},
    {name='Up',dx=0,dy=-1,back='Down'},
}
function M.attempt(ctx)
    local x,y=ctx.pos();local gx,gy=ctx.stairs()
    if x~=gx or y~=gy then return 'replan' end
    if not ctx.ready() then return 'paused' end
    local sig=ctx.signature()
    for _,dir in ipairs(dirs) do
        local nx,ny=x+dir.dx,y+dir.dy
        if ctx.can_leave(x,y,nx,ny,dir) then
            ctx.record('stair_retry_leave',dir.name..';origin='..x..':'..y)
            local outcome=ctx.move(dir,gx,gy)
            if outcome=='battle' then return 'battle' end
            if ctx.signature()~=sig then return 'changed' end
            if outcome=='paused' then return 'paused' end
            local px,py=ctx.pos()
            if px==nx and py==ny then
                if not ctx.ready() then return 'paused' end
                local back={name=dir.back,dx=-dir.dx,dy=-dir.dy}
                ctx.record('stair_retry_return',back.name..';target='..gx..':'..gy)
                outcome=ctx.move(back,gx,gy)
                if outcome=='battle' then return 'battle' end
                if ctx.signature()~=sig then return 'changed' end
                if outcome=='paused' then return 'paused' end
                px,py=ctx.pos()
                if px==gx and py==gy then return 'returned' end
                return 'replan' -- Never keep holding a direction after an unexpected move.
            elseif px~=x or py~=y then return 'replan' end
            -- A blocked candidate may be followed by another safe neighbor.
        end
    end
    return 'no_safe_neighbor'
end
return M
