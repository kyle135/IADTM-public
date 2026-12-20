#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A built-in game for the finished NES ZedBoard design, without a new place and route.

    patch_game.py INITS.txt BASE_PRG.hex BASE_CHR_LO.hex BASE_CHR_HI.hex GAME.nes OUT.tcl BIT

Run by `make jtag_bit GAME=<game.nes>`. INITS.txt is every PRG and CHR plane block RAM's
INIT_00..INIT_7F as the routed design holds them (game_inits.tcl). Each RAMB36 is 32K x 1. Which 32 KB and which data bit each one
holds is found by matching it against the base game's own images (BASE_*.hex, the
cartridge the design was built with): every block RAM must match exactly one place, or
nothing is written. OUT.tcl then sets the new game's INITs and the card settings' power-up
values (as nes_zedboard_top.sv latches them from a card's header), reads the INITs back
and writes BIT.
"""
import sys

def read_hex(path):
    return bytes(int(l, 16) for l in open(path) if l.strip())

def cell_bits(inits):
    bits = bytearray(32768)
    for i, v in enumerate(inits):
        n = int(v.split("'h")[1], 16)
        for b in range(256):
            bits[i * 256 + b] = (n >> b) & 1
    return bytes(bits)

def column(data, block, bit):
    return bytes((data[block * 32768 + a] >> bit) & 1 for a in range(32768))

def inits_of(bits):
    out = []
    for i in range(128):
        n = 0
        for b in range(256):
            n |= bits[i * 256 + b] << b
        out.append("256'h%064X" % n)
    return out

def planes(chr_rom):
    """The two CHR planes (nes_vga_bg_test): plane address = CHR address without bit 3."""
    lo, hi = bytearray(65536), bytearray(65536)
    if chr_rom:
        for a in range(65536):
            c = ((a >> 3) << 4) | (a & 7)
            lo[a] = chr_rom[c % len(chr_rom)]
            hi[a] = chr_rom[(c | 8) % len(chr_rom)]
    return bytes(lo), bytes(hi)

def main(a):
    inits_txt, prg_hex, lo_hex, hi_hex, game, out_tcl, bit = a
    base = {"prg": read_hex(prg_hex), "lo": read_hex(lo_hex), "hi": read_hex(hi_hex)}
    cells = []
    for line in open(inits_txt):
        name, width, _ext, vals = line.split()
        assert width == "1", line[:80]
        kind = "prg" if "r_prg_reg" in name else "lo" if "r_chr_lo" in name else "hi"
        cells.append((name, kind, cell_bits(vals.split(","))))
    assert len(base["prg"]) == 262144 and len(base["lo"]) == len(base["hi"]) == 65536
    cols = {k: {(blk, bit): column(d, blk, bit) for blk in range(len(d) // 32768) for bit in range(8)}
            for k, d in base.items()}
    where = {}
    for name, kind, bits in cells:
        hits = [k for k, c in cols[kind].items() if c == bits]
        if len(hits) != 1:
            sys.exit(f"{name}: matches {len(hits)} places in the base game, not 1")
        where[name] = (kind, hits[0])
    used = sorted((k, p) for k, p in where.values())
    if len(set(used)) != len(used) or len(used) != 64 + 16 + 16:
        sys.exit("the block RAMs do not cover the PRG and CHR images exactly once")

    d = open(game, "rb").read()
    h = d[:16]
    assert h[:4] == b"NES\x1a", game
    prg_n, chr_n = h[4] * 16384, h[5] * 8192
    mapper = (h[7] & 0xF0) | (h[6] >> 4)
    start = 16 + (512 if h[6] & 4 else 0)
    prg, chr_rom = d[start:start + prg_n], d[start + prg_n:start + prg_n + chr_n]
    assert len(prg) == prg_n and len(chr_rom) == chr_n and prg_n <= 262144 and chr_n <= 131072
    new = {"prg": bytes(prg[i % prg_n] for i in range(262144))}
    new["lo"], new["hi"] = planes(chr_rom)
    prg_mask = prg_n - 1
    chr_mask = chr_n - 1 if chr_n else 8191
    regs = {f"r_mapper_reg[{i}]": (mapper >> i) & 1 for i in range(8)}
    regs["r_mirror_v_reg"] = h[6] & 1
    regs["r_chr_ram_reg"] = int(chr_n == 0)
    regs.update({f"r_chr_mask_reg[{i}]": (chr_mask >> i) & 1 for i in range(13, 17)})
    regs.update({f"r_prg_mask_reg[{i}]": (prg_mask >> i) & 1 for i in range(14, 18)})

    t = ["open_checkpoint [lindex $argv 0]", "set bad 0"]
    for name, (kind, (blk, b)) in where.items():
        v = inits_of(column(new[kind], blk, b))
        t.append(f"set c [get_cells {{{name}}}]")
        t.append("set_property -dict [list " + " ".join(f"INIT_{i:02X} {x}" for i, x in enumerate(v)) + "] $c")
        t.append(f"if {{[get_property INIT_00 $c] ne \"{v[0]}\" || [get_property INIT_7F $c] ne \"{v[127]}\"}} {{incr bad}}")
    for r, val in regs.items():
        t.append(f"set r [get_cells {{{r}}}]")
        t.append(f"if {{[llength $r] != 1}} {{puts \"ERROR: no register {r}\"; exit 1}}")
        t.append(f"set_property INIT 1'b{val} $r")
    t.append('if {$bad} {puts "ERROR: $bad block RAMs did not take their INIT"; exit 1}')
    t.append(f"write_bitstream -force {{{bit}}}")
    open(out_tcl, "w").write("\n".join(t) + "\n")
    print(f"{game}: mapper {mapper}, PRG {prg_n >> 10} KB, CHR {'%d KB' % (chr_n >> 10) if chr_n else 'RAM'}, "
          f"{'vertical' if h[6] & 1 else 'horizontal'}; 96 block RAMs placed")

if __name__ == "__main__":
    main(sys.argv[1:])
