-- MAME autoboot script for md's Gate 9 comparison (for the genesis driver of MAME 0.285,
-- and of 0.242, whose ports have other names; see ../README.md). Records every frame into <MAME_OUT>/frames.raw: a text line
-- "<frame> <width> <height>", then the pixels as 32-bit ARGB words; presses the buttons
-- of MAME_PADS ("<frame>:<length>:<buttons> ...", as md_play's --pads) on pad 1; and
-- exits after MAME_FRAMES frames.
local out     = os.getenv("MAME_OUT")
local last    = tonumber(os.getenv("MAME_FRAMES") or "60")
local machine = manager.machine
local screen  = machine.screens[":megadriv"]
-- Pad 1's ports: 0.285 has the one plugged in, 0.242 the 3- and 6-button pads side by side
-- (a setting selects one), so the buttons go to both.
local pads    = {}
for _, tag in ipairs({ ":ctrl1:mdpad:PAD", ":PAD1_3B", ":PAD1_6B" }) do
    local port = machine.ioport.ports[tag]
    if port then table.insert(pads, port) end
end
if #pads == 0 then
    for tag, _ in pairs(machine.ioport.ports) do print("port: " .. tag) end
    error("no pad 1 port")
end
local file    = io.open(out .. "/frames.raw", "wb")
local frame   = 0

local presses = {}
for f, n, b in string.gmatch(os.getenv("MAME_PADS") or "", "(%d+):(%d+):([%u+]+)") do
    table.insert(presses, { first = tonumber(f), last = tonumber(f) + tonumber(n) - 1, buttons = "+" .. b .. "+" })
end
local names = {}
for _, b in ipairs({ "UP", "DOWN", "LEFT", "RIGHT", "A", "B", "C", "START" }) do
    names[b] = {}
    for _, pad in ipairs(pads) do
        for name, field in pairs(pad.fields) do
            if string.upper(name) == "P1 " .. b or (b == "START" and string.find(string.upper(name), "START")) then
                table.insert(names[b], field)
            end
        end
    end
    if #names[b] == 0 then
        for _, pad in ipairs(pads) do for name, _ in pairs(pad.fields) do print("field: " .. name) end end
        error("pad 1 has no " .. b)
    end
end

emu.register_frame_done(function()
    frame = frame + 1
    file:write(string.format("%d %d %d\n", frame, screen.width, screen.height))
    file:write((screen:pixels()))
    for b, fields in pairs(names) do
        local on = 0
        for _, p in ipairs(presses) do
            if frame >= p.first and frame <= p.last and string.find(p.buttons, "+" .. b .. "+", 1, true) then on = 1 end
        end
        for _, field in ipairs(fields) do field:set_value(on) end
    end
    if frame >= last then
        file:close()
        io.open(out .. "/done", "w"):close()      -- for the Makefile: the recording is complete
        machine:exit()
    end
end)
