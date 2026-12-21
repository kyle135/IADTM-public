-- MAME autoboot script for ng's Gate 9 runs of commercial games (written for MAME 0.242's
-- aes driver): MAME's side of ng_game_tb. Presses player 1's buttons from the same file and
-- writes the pictures around the same frames, for sw/ng_game_cmp.py.
--   MAME_OUT     directory for fNNNNN.raw (320 x 224 ARGB) and ym.txt (each frame's YM2610
--                writes and auto-animation counter)
--   MAME_FRAMES  frames to run
--   MAME_SHOTS   a picture every this many frames, as ng_game_tb's +SHOTS
--   MAME_NEAR    and this many frames before and after each (the two machines' programs do
--                not stay on the same frame)
--   MAME_INPUT   lines "frame buttons", as ng_game_tb's +INPUT
-- Frames are numbered as in ng_mame_dump.lua, where a picture belongs to the frame before.
local out   = os.getenv("MAME_OUT")
local last  = tonumber(os.getenv("MAME_FRAMES") or "600")
local shots = tonumber(os.getenv("MAME_SHOTS") or "60")
local near  = tonumber(os.getenv("MAME_NEAR") or "4")

local machine = manager.machine
local screen  = machine.screens[":screen"]
local ports   = machine.ioport.ports
local joy     = ports[":ctrl1:joy:JOY"]
local keys    = ports[":ctrl1:joy:START_SELECT"]
local names   = { "P1 Up", "P1 Down", "P1 Left", "P1 Right", "P1 A", "P1 B", "P1 C", "P1 D" }

local input = {}
if os.getenv("MAME_INPUT") then
    for l in io.lines(os.getenv("MAME_INPUT")) do
        local f, b = l:match("^%s*(%d+)%s+(%x+)")
        if f then input[tonumber(f)] = tonumber(b, 16) end
    end
end

-- Keep the tap's handler referenced, or it is removed.
local n_ym, frame = 0, 0
local vram = machine.devices[":maincpu"].spaces["program"]
local ym = assert(io.open(out .. "/ym.txt", "w"))
ym_tap = machine.devices[":audiocpu"].spaces["io"]:install_write_tap(0x0000, 0xffff, "ng_ym", function(offset, data, mask)
    if (offset & 0xfc) == 4 then n_ym = n_ym + 1 end
end)

emu.register_frame_done(function()
    frame = frame + 1
    local n = frame - 1
    local d = n % shots
    if n > near and (d <= near or d >= shots - near) then
        local px = screen:pixels()
        local f = assert(io.open(string.format("%s/f%05d.raw", out, n), "wb"))
        f:write(px)
        f:close()
    end
    ym:write(string.format("%d %d %d\n", frame, n_ym, vram:read_u16(0x3c0006) & 7))
    n_ym = 0
    local b = input[frame]
    if b then
        for i = 0, 7 do joy.fields[names[i + 1]]:set_value((b >> i) & 1) end
        keys.fields["P1 Start"]:set_value((b >> 8) & 1)
        keys.fields["P1 Select"]:set_value((b >> 9) & 1)
    end
    if frame >= last then
        ym_tap:remove()
        ym:close()
        machine:exit()
    end
end)
