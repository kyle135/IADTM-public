-- MAME autoboot script (written for MAME 0.242's Neo Geo sets): write a cartridge's ROMs as
-- the console sees them. A set whose cartridge decrypts its ROMs (an SMA or CMC chip) is
-- encrypted as dumped; MAME decrypts it in its memory regions when it starts, and this
-- script saves those regions into <MAME_OUT> for ng_cart_image.py (--p-be: P is big-endian):
--   p.p1  P ROM (the SMA chip's own ROM included)   s.s1  S ROM (from inside the C ROMs)
--   c1.c1, c2.c2  C ROM, even and odd bytes
-- The M and V ROMs of these sets are not encrypted: use the dumps.
-- Run it on the game's own set (mame garou), not on aes -cart1, where the regions stay
-- encrypted. See the board README, "Garou".
local out = os.getenv("MAME_OUT")
local mem = manager.machine.memory.regions
local STEP = 1 << 16

local function save(name, tag, by, at)
    local r = mem[tag]
    if not r then error("no region " .. tag) end
    local f = assert(io.open(out .. "/" .. name, "wb"))
    local b = {}
    for a = at, r.size - 1, by do
        b[#b + 1] = string.char(r:read_u8(a))
        if #b == STEP then f:write(table.concat(b)) b = {} end
    end
    f:write(table.concat(b))
    f:close()
    print(string.format("%s: %s", name, tag))
end

save("p.p1", ":cslot1:maincpu", 1, 0)
save("s.s1", ":cslot1:fixed", 1, 0)
save("c1.c1", ":cslot1:sprites", 2, 0)
save("c2.c2", ":cslot1:sprites", 2, 1)
manager.machine:exit()
