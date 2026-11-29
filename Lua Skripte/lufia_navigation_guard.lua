-- Detect repeated movement cycles; follow a short validated path to break them.
-- Pure state, no emulator input, no RAM writes and no invented wall/blocked edges.
local M={}
function M.new(options)
    local cfg={repetitions=3,max_period=6,commit_steps=8,max_recoveries=3,progress_cells=10}
    for k,v in pairs(options or {}) do cfg[k]=v end
    local self={context=nil,history={},lock=nil,recoveries=0}
    function self.reset(context)
        self.context=context;self.history={};self.lock=nil;self.recoveries=0
        self.x,self.y=nil,nil
    end
    local function period()
        local h=self.history
        for p=2,cfg.max_period do
            if #h>=p*cfg.repetitions then
                local repeats=true
                for i=#h-p*cfg.repetitions+1,#h-p do
                    if h[i]~=h[i+p] then repeats=false;break end
                end
                if repeats then return p end
            end
        end
    end
    -- goal is a descriptor owned by the caller. valid_goal and safe_step must use
    -- CURRENT observations; a stored route never grants permission by itself.
    function self.plan(x,y,context,goal,path,valid_goal,safe_step)
        if self.context~=context then self.reset(context) end
        if self.x and math.abs(x-self.x)+math.abs(y-self.y)>1 then
            self.reset(context) -- manual displacement / portal; discard old inputs
        end
        if self.x~=x or self.y~=y then
            self.history[#self.history+1]=x..':'..y
            if #self.history>cfg.max_period*cfg.repetitions then table.remove(self.history,1) end
            self.x,self.y=x,y
        end
        local lock=self.lock
        if lock then
            if lock.next_x==x and lock.next_y==y then
                table.remove(lock.path,1);lock.x,lock.y=x,y
                lock.next_x,lock.next_y=nil,nil
            elseif lock.x~=x or lock.y~=y then self.lock=nil end
            if self.lock and #lock.path==0 then self.lock=nil end
        end
        local signal
        local p=not self.lock and period()
        if p and #path>0 then
            self.recoveries=self.recoveries+1
            if self.recoveries>cfg.max_recoveries then
                return nil,nil,{kind='exhausted',period=p,recoveries=self.recoveries}
            end
            local segment={}
            for i=1,math.min(#path,cfg.commit_steps) do segment[i]=path[i] end
            self.lock={goal=goal,path=segment,x=x,y=y}
            signal={kind='recovery',period=p,recoveries=self.recoveries,steps=#segment}
        end
        lock=self.lock
        if lock then
            local direction=lock.path[1]
            if not valid_goal(lock.goal) or not safe_step(x,y,direction,lock.goal) then
                self.lock=nil
                return goal,path,{kind='cancelled',recoveries=self.recoveries}
            end
            lock.next_x,lock.next_y=x+direction.dx,y+direction.dy
            return lock.goal,lock.path,signal
        end
        -- Sustained movement into distinct cells permits another recovery later
        -- on the same floor; shuttling within the same cycle does not reset it.
        local unique,count={},0
        for _,cell in ipairs(self.history) do
            if not unique[cell] then unique[cell]=true;count=count+1 end
        end
        if count>=cfg.progress_cells then self.recoveries=0 end
        return goal,path,signal
    end
    return self
end
return M
