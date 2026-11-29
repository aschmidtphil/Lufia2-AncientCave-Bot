-- Lufia 2: erster automatischer Erkundungsbot für BizHawk
-- Voraussetzung: Savestate in Slot 1, direkt vor dem Höhleneingang.

local SLOT = 1
local ENTRY_FRAMES = 18   -- Bei Bedarf anpassen, um die Treppe zu erreichen
local LOAD_FRAMES = 240   -- Ladeanimation der Ahnenhöhle abwarten
local STEPS_PER_RUN = 120
local DIRECTIONS = {"Up", "Down", "Left", "Right"}

local function advance(frames, buttons)
    for i = 1, frames do
        joypad.set(buttons or {}, 1)
        emu.frameadvance()
    end
end

math.randomseed(os.time())
local run = 0

while true do
    run = run + 1
    console.log("Durchlauf " .. run .. ": lade Slot " .. SLOT)

    if not savestate.loadslot(SLOT) then
        error("Savestate in Slot " .. SLOT .. " nicht gefunden!")
    end

    -- Vom gespeicherten Eingang aus in die Hoehle laufen
    advance(ENTRY_FRAMES, {Up = true})
    advance(LOAD_FRAMES, {})
    console.log("Erkundung gestartet")

    for step = 1, STEPS_PER_RUN do
        local direction = DIRECTIONS[math.random(#DIRECTIONS)]
        local duration = math.random(8, 22)
        advance(duration, {[direction] = true})
        advance(2, {})

        if step % 20 == 0 then
            console.log("Durchlauf " .. run .. ": " .. step .. " Bewegungsversuche")
        end
    end

    console.log("Durchlauf beendet; starte neu")
end
