-- Manual inspection only: do not run alongside a controller bot.
local source=debug.getinfo(1,'S').source:gsub('^@','')
-- BizHawk's "main" chunk runs with the script folder as working directory.
local folder=source:match('^(.*[/\\])') or './'
local path=folder..'lufia_live_monitor.lua'
local loader,why=loadfile(path)
if not loader and package.config:sub(1,1)=='\\' then
    path=path:gsub('\195([\128-\191])',function(c) return string.char(c:byte()+64) end)
             :gsub('\194([\160-\191])',function(c) return c end)
    loader,why=loadfile(path)
end
local module=assert(loader,why)()
local monitor=module.new({output_dir=folder..'../Lufia_RAM_Lab'})
if event and event.onexit then event.onexit(function() monitor.finish('Lua gestoppt') end,'Lufia Monitor Abschluss') end
while not monitor.closed do
    monitor.tick()
    emu.frameadvance()
end
monitor.finish('Fenster geschlossen')
