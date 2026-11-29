-- Lufia II (German) / BizHawk -- read-only staircase candidate monitor
-- Discovered from snapshots 0058, 0066, 0067.
-- WRAM offset 7F:E6AB => 0x1E6AB; 7F:E6AC => 0x1E6AC.
-- During floor transitions these bytes may be transient; verify in stable gameplay.
local function r(address)
  return memory.read_u8(address, 'WRAM')
end
while true do
  local px,py = r(0x06BA),r(0x06E2)
  local sx,sy = r(0x1E6AB),r(0x1E6AC)
  local spawnx,spawny = r(0x1E6A9),r(0x1E6AA)
  gui.text(4, 8, string.format('Maxim (%d,%d)',px,py))
  gui.text(4, 22, string.format('Treppe? (%d,%d)',sx,sy))
  gui.text(4, 36, string.format('Start? (%d,%d)',spawnx,spawny))
  gui.text(4, 50, string.format('Abstand: %+d X, %+d Y',sx-px,sy-py))
  emu.frameadvance()
end
