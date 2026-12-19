-- MAME autoboot script for ng's Gate 9 comparison (written for MAME 0.242's aes driver).
-- Writes each frame's pixels as raw ARGB, <MAME_OUT>/fNNNNN_320x224_<bytes>.raw, frame 1
-- being the first after reset (frames end at line $1F0, the vertical blank); counts the
-- 68000's writes to REG_VRAMRW ($3C0002) while the raster is on lines $10E-$1EF, and all
-- of them, into <MAME_OUT>/writes.txt (with the line at the frame's end);
-- logs the Z80's writes to the YM2610 (time in seconds, port 0-3, data in hex) in
-- <MAME_OUT>/ym.txt;
-- holds P1's buttons MAME_JOY (hex: D, C, B, A, right, left, down, up; 1 = pressed) from
-- the end of frame MAME_JOY_FRAME, as ng_cart_tb's +JOY and +JOY_FRAME do; and exits
-- after MAME_FRAMES frames, the last picture written being frame MAME_FRAMES - 1.
--
-- screen:pixels() in a frame_done callback gives the picture drawn during the frame
-- before (by then the screen has swapped its two bitmaps): at the end of frame 1 it is
-- still blank, and at the end of frame 2 it holds what was drawn while the program was
-- setting up in frame 1. So the pixels taken at the end of frame n are written as frame
-- n - 1, and those at the end of frame 1 are dropped.
local out    = os.getenv("MAME_OUT")
local last   = tonumber(os.getenv("MAME_FRAMES") or "8")
local joy    = tonumber(os.getenv("MAME_JOY") or "0", 16)
local joy_at = tonumber(os.getenv("MAME_JOY_FRAME") or "2")

local machine = manager.machine
local screen  = machine.screens[":screen"]
local space   = machine.devices[":maincpu"].spaces["program"]
local names   = { "P1 Up", "P1 Down", "P1 Left", "P1 Right", "P1 A", "P1 B", "P1 C", "P1 D" }
local frame, act_wr, all_wr = 0, 0, 0
local first_wr = false
local writes = io.open(out .. "/writes.txt", "w")

-- 0.242's Lua has no screen vpos, so the raster line is read from REG_LSPCMODE, whose
-- bits 15-7 are MAME's line counter ($F8-$1FF, vpos + $100), the numbering ng uses.
local function line()
    return space:read_u16(0x3c0006) >> 7
end

-- Keep the tap's handler referenced, or it is removed.
vram_tap = space:install_write_tap(0x3c0002, 0x3c0003, "ng_vramrw", function(offset, data, mask)
    all_wr = all_wr + 1
    if not first_wr then
        first_wr = true
        print(string.format("first VRAM write in frame %d, line %x, time %.6f s", frame + 1, line(), machine.time:as_double()))
    end
    local v = line()
    if v >= 0x10e and v <= 0x1ef then act_wr = act_wr + 1 end
end)

-- The Z80 decodes A7-A0 alone, and has B on A15-A8 in an IN or OUT.
local ym = io.open(out .. "/ym.txt", "w")
ym_tap = machine.devices[":audiocpu"].spaces["io"]:install_write_tap(0x0000, 0xffff, "ng_ym", function(offset, data, mask)
    if (offset & 0xfc) == 4 then
        ym:write(string.format("%.9f %d %02x\n", machine.time:as_double(), offset & 3, data & 0xff))
    end
end)

emu.register_frame_done(function()
    frame = frame + 1
    if frame > 1 then
        local px = screen:pixels()
        local f = io.open(string.format("%s/f%05d_%dx%d_%d.raw", out, frame - 1, screen.width, screen.height, #px), "wb")
        f:write(px)
        f:close()
    end
    writes:write(string.format("%d %d %d %x\n", frame, act_wr, all_wr, line()))
    writes:flush()
    act_wr, all_wr = 0, 0
    if frame == joy_at and joy ~= 0 then
        local fields = machine.ioport.ports[":ctrl1:joy:JOY"].fields
        for b = 0, 7 do
            if (joy >> b) & 1 == 1 then fields[names[b + 1]]:set_value(1) end
        end
    end
    if frame >= last then
        vram_tap:remove()
        ym_tap:remove()
        writes:close()
        ym:close()
        machine:exit()
    end
end)
