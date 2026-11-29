-- Lufia II (DE) / BizHawk: Explorer + experimentelle Kampferkennung / Flucht v3
-- Vorher: Savestate in Slot 1, eine Bewegung vor dem Hoehleneingang.
-- Immer nur dieses eine Steuerungsskript in der Lua Console aktiv lassen.

local SLOT = 1
local ENTRY_FRAMES = 18
local LOAD_FRAMES = 240
local MAX_ACTIONS = 220
local MOVE_FRAMES = 8
local REST_FRAMES = 4
local directions = {"Up", "Down", "Left", "Right"}
local offsets = {
  Up = {0,-1}, Down = {0,1}, Left = {-1,0}, Right = {1,0}
}

memory.usememorydomain("WRAM")
math.randomseed(os.time())

local function ram(addr) return memory.read_u8(addr) end
local function position() return ram(0x06BA), ram(0x06E2) end
-- Forschungshinweis: Laut Lufia2Decomp ist 0A13 waehrend
-- Kampfaufbau und Kampfschleife FF. Fuer DE-ROM noch zu validieren!
local function battle_candidate() return ram(0x0A13) == 0xFF end
local function frame(buttons)
  joypad.set(buttons or {}, 1)
  emu.frameadvance()
end
local function advance(n, buttons)
  for _=1,n do frame(buttons) end
end
local function press(button, n)
  advance(n or 2, {[button] = true})
  advance(4, {})
end
local function key(x,y) return x .. "," .. y end
local function distance(x1,y1,x2,y2)
  return math.abs(x2-x1) + math.abs(y2-y1)
end
local function select_direction(x,y,visited,blocked)
  local options = {}
  local best = math.huge
  for _,dir in ipairs(directions) do
    local dx,dy = offsets[dir][1],offsets[dir][2]
    local score = (visited[key(x+dx,y+dy)] or 0)*2
      + (blocked[key(x,y) .. "/" .. dir] or 0)*5
      + math.random()*0.8
    if score < best then best = score; options = {dir} end
  end
  return options[1]
end

local function flee()
  console.log(string.format("Kampf erkannt: 0A13=%02X 11E7=%02X",
    ram(0x0A13), ram(0x11E7)))

  -- Bei Kampfbeginn ggf. erst die Einblendungen abwarten.
  advance(90, {})
  if not battle_candidate() then
    console.log("Kampf bereits beendet, Erkundung fortsetzen")
    return true
  end

  -- EIN kontrollierter Fluchtversuch:
  -- Down bleibt waehrend des A-Drucks gehalten.
  -- 90 Frames Down, dann 3 Frames Down + A gleichzeitig.
  advance(90, {Down=true})
  advance(3, {Down=true, A=true})
  advance(210, {})

  console.log(string.format("Nach Fluchtversuch: 0A13=%02X 11E7=%02X",
    ram(0x0A13), ram(0x11E7)))
  if not battle_candidate() then
    console.log("Kampf beendet: zurueck zur Erkundung")
    advance(30, {})
    return true
  end

  -- Absichtlich kein zweiter A-Druck! Wir kennen den Menuezustand nicht.
  -- Skript anhalten, damit wir die reale Reaktion im Spiel ansehen koennen.
  error("Flucht nicht bestaetigt: Bot angehalten, um Fehlangriffe zu vermeiden")
end

local run = 0
while true do
  run = run + 1
  assert(savestate.loadslot(SLOT), "Savestate Slot 1 nicht gefunden")
  console.log("Durchlauf " .. run)
  advance(ENTRY_FRAMES, {Up=true})
  advance(LOAD_FRAMES, {})
  local visited,blocked = {},{}
  local x,y = position()
  visited[key(x,y)] = 1
  local discoveries = 1
  local actions = 0
  local finished = false
  while actions < MAX_ACTIONS and not finished do
    if battle_candidate() then
      if not flee() then finished = true end
    else
      local dir = select_direction(x,y,visited,blocked)
      local oldx,oldy = x,y
      advance(MOVE_FRAMES,{[dir]=true})
      advance(REST_FRAMES,{})
      if not battle_candidate() then
        x,y = position()
        if x==oldx and y==oldy then
          local k=key(oldx,oldy).."/"..dir
          blocked[k]=(blocked[k] or 0)+1
        elseif distance(oldx,oldy,x,y)>5 then
          -- Teleport/Kartenwechsel; Positionsgedaechtnis neu aufbauen.
          console.log(string.format("Kartenwechsel? (%d,%d) -> (%d,%d)",oldx,oldy,x,y))
          visited,blocked={},{}
          visited[key(x,y)]=1
        else
          local k=key(x,y)
          if not visited[k] then discoveries=discoveries+1 end
          visited[k]=(visited[k] or 0)+1
        end
      end
      actions=actions+1
      if actions%30==0 then
        console.log(string.format("Aktionen=%d neue Zielpositionen=%d pos=(%d,%d) 0A13=%02X 11E7=%02X",
          actions,discoveries,x,y,ram(0x0A13),ram(0x11E7)))
      end
    end
  end
  console.log(string.format("Ende Durchlauf %d: Aktionen=%d, Positionen=%d",run,actions,discoveries))
end
