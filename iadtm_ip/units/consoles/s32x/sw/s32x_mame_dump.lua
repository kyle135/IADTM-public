-- MAME autoboot script for the 32X's Gate 6 comparison (32x driver of MAME 0.242): the Mega
-- Drive's recorder (MD_DUMP = md/sw/md_mame_dump.lua), after one correction. MAME reads
-- $A15100 without ADEN and RES, so a program that reads it, sets FM and writes it back
-- switches MAME's 32X off; Sega's manual (3.2.1) has both bits readable. They are given as last
-- written.
local space = manager.machine.devices[":maincpu"].spaces["program"]
local low = 0
TAPS = {                                        -- Global: a collected tap stops working
    space:install_write_tap(0xa15100, 0xa15101, "control_w", function(_, data, mask)
        if mask & 0xff ~= 0 then low = data & 3 end
    end),
    space:install_read_tap(0xa15100, 0xa15101, "control_r", function(_, data, _) return data | low end),
}
dofile(os.getenv("MD_DUMP"))
