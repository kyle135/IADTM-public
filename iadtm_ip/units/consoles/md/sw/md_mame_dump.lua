-- MAME autoboot script for md's Gate 9 comparison (written for MAME 0.285's genesis
-- driver; see ../README.md). Records every frame into <MAME_OUT>/frames.raw: a text line
-- "<frame> <width> <height>", then the pixels as 32-bit ARGB words; presses the buttons
-- of MAME_PADS ("<frame>:<length>:<buttons> ...", as md_play's --pads) on pad 1; and
-- exits after MAME_FRAMES frames.
local out     = os.getenv("MAME_OUT")
local last    = tonumber(os.getenv("MAME_FRAMES") or "60")
local machine = manager.machine
local screen  = machine.screens[":megadriv"]
local fields  = machine.ioport.ports[":ctrl1:mdpad:PAD"].fields
local file    = io.open(out .. "/frames.raw", "wb")
local frame   = 0

local presses = {}
for f, n, b in string.gmatch(os.getenv("MAME_PADS") or "", "(%d+):(%d+):([%u+]+)") do
    table.insert(presses, { first = tonumber(f), last = tonumber(f) + tonumber(n) - 1, buttons = "+" .. b .. "+" })
end
local names = {}
for _, b in ipairs({ "UP", "DOWN", "LEFT", "RIGHT", "A", "B", "C", "START" }) do
    for name, field in pairs(fields) do
        if string.upper(name) == "P1 " .. b or (b == "START" and string.find(string.upper(name), "START")) then
            names[b] = field
        end
    end
    if not names[b] then
        for name, _ in pairs(fields) do print("field: " .. name) end
        error("pad 1 has no " .. b)
    end
end

emu.register_frame_done(function()
    frame = frame + 1
    file:write(string.format("%d %d %d\n", frame, screen.width, screen.height))
    file:write((screen:pixels()))
    for b, field in pairs(names) do
        local on = 0
        for _, p in ipairs(presses) do
            if frame >= p.first and frame <= p.last and string.find(p.buttons, "+" .. b .. "+", 1, true) then on = 1 end
        end
        field:set_value(on)
    end
    if frame >= last then
        file:close()
        machine:exit()
    end
end)
