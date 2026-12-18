#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Print the SCU probe's log (Saturn Gate 4 step 7) from a dump of WRAM-H.

The input is raw bytes from H'060C_0000 (the log, ../cdb_probe/cdb_log.h), as a RAM
dump of the Saturn gives them or as the ZedBoard bench writes them
(scu_probe_ram.bin); if it reaches H'060D_0000 the DSP's RAMs as read back follow, 1 KB
a program. Each record is printed with what it measures; a 32-bit value is two of the
record's 16-bit columns, high half first (scu_probe.c). The DSP programs' records are
compared with scu_dsp_ref.py's prediction (mk_scu_probe.py), word by word when the
dumps are there.

    scu_probe_log.py DUMP [--base HEX] [--check-dsp]

--base: the dump's first address when it does not start at H'060C_0000 (a whole
WRAM-H dump starts at H'0600_0000). --check-dsp: exit 1 unless every DSP program
matched the model (true of our RTL, which follows the model; on the Saturn a
difference is a finding, not a failure).
"""

import argparse
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mk_scu_probe as mk  # noqa: E402

LOG = 0x060C_0000
DUMPS = 0x060D_0000
MAGIC = 0x5343_5550        # "SCUP"
NONE = 0xFFFF_FFFF

G_NAMES = ["WRAM-H to WRAM-H", "VDP1 to WRAM-H, DxWA 0", "VDP1 to WRAM-H, DxWA 1",
           "VDP1 to WRAM-H, DxWA 2", "VDP1 to WRAM-H, DxWA 3", "WRAM-L to VDP1",
           "VDP1 to VDP1", "WRAM-H to VDP1, DxRA 0", "WRAM-H to VDP1, DxWA 2",
           "WRAM-H to VDP1, DxWA 0", "WRAM-H to VDP1, DxWA 3", "level 1, count 0",
           "WRAM-H to VDP2 VRAM", "unaligned both ends"]
H_NAMES = ["two legal entries, RUP+WUP", "second entry WRAM-H to WRAM-H",
           "one entry, no WUP", "three entries, WUP"]


def ticks(t):
    return "none" if t == NONE else f"{t} ticks ({t * 8 / 26.8465:.1f} us)"


def ist_bits(v):
    names = {5: "DSP", 9: "END2", 10: "END1", 11: "END0", 12: "ILL"}
    on = [n for b, n in names.items() if v >> b & 1]
    return f"{v:08X} [{' '.join(on) or '-'}]"


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("dump")
    ap.add_argument("--base", type=lambda s: int(s, 16), default=LOG)
    ap.add_argument("--check-dsp", action="store_true")
    a = ap.parse_args()

    data = open(a.dump, "rb").read()
    if not a.base <= LOG < a.base + len(data):
        sys.exit("scu_probe_log: the dump does not reach H'060C_0000")
    log = data[LOG - a.base:]
    magic, ver, step, count = struct.unpack(">4I", log[:16])
    if magic != MAGIC:
        sys.exit(f"scu_probe_log: no probe log here (magic {magic:08X})")
    print(f"SCU probe V{ver}: step {'DONE' if step == 0xFF else f'{step:X}'}, {count} records")
    dumps = data[DUMPS - a.base:] if a.base + len(data) > DUMPS else b""

    progs = [mk.run(*p) for p in mk.PROGRAMS]
    bad_dsp = 0
    for i in range(count):
        tag, *v = struct.unpack(">7H", log[16 + 20 * i:16 + 20 * i + 14])
        valid, t = struct.unpack(">HI", log[16 + 20 * i + 14:16 + 20 * i + 20])
        x = [(v[0] << 16) | v[1], (v[2] << 16) | v[3], (v[4] << 16) | v[5]]
        s, n = tag >> 8, (tag >> 4) & 0xF
        raw = " ".join(f"{w:04X}" for w in v)
        print(f"{tag:03X}  {raw}  {t:08X}  ", end="")
        if tag == 0x000:
            print(f"clock: TVSTAT {x[0] & 0xFFFF:04X}, {t} ticks a frame over {x[2]} frames"
                  f" ({t * 8 * 59.94 / 1e6 if t else 0:.4f} MHz if 59.94 Hz)")
        elif tag == 0x100:
            print(f"DSTA idle {x[0]:08X}, H'60 reads {x[1]:08X}, DSTA after DSTP {x[2]:08X}")
        elif tag in (0x11F,):
            print(f"64 KB level 0: end after {ticks(t)}, IST {ist_bits(x[0])}, "
                  f"D0R {x[1]:08X}, D0W {x[2]:08X}")
        elif tag == 0x12F:
            print(f"levels 0 and 1: {ticks(t)}; level 1 end {ticks(x[0])}, "
                  f"level 0 end {ticks(x[1])}, IST {ist_bits(x[2])}")
        elif s == 1 and n in (1, 2):
            print(f"DSTA {x[0]:08X} at {ticks(t)}, IST {ist_bits(x[1])}")
        elif tag == 0x130:
            print(f"DSTP after {ticks(t)}: DSTA {x[0]:08X} then {x[1]:08X}, IST {ist_bits(x[2])}")
        elif tag == 0x131:
            print(f"after DSTP: D0R {x[0]:08X}, D0W {x[1]:08X}, bytes written {x[2]}")
        elif tag == 0x132:
            print(f"a start after DSTP: {ticks(t)}, IST {ist_bits(x[0])}, H'60 {x[1]:08X}, "
                  f"DSTA {x[2]:08X}")
        elif s == 2 and tag & 0xF == 0:
            print(f"{G_NAMES[n] if n < len(G_NAMES) else n}: {ticks(t)}, IST {ist_bits(x[0])}, "
                  f"{v[2]} halfwords written (first 16: {v[3]:016b}), DxW {x[2]:08X}")
        elif s == 2:
            print(f"    up to +{t}, DxR {x[0]:08X}, first longwords {x[1]:08X} {x[2]:08X}")
        elif s == 3 and tag & 0xF == 0:
            print(f"indirect, {H_NAMES[n] if n < len(H_NAMES) else n}: {ticks(t)}, "
                  f"IST {ist_bits(x[0])}, D0W {x[1]:08X}, D0R {x[2]:08X}")
        elif s == 3:
            print(f"    halfwords written: VDP1 {v[0]}, WRAM-H {v[1]}; first 16 "
                  f"{v[2]:016b} {v[3]:016b}; WRAM-H first {x[2]:08X}")
        elif s == 4 and n < len(progs):
            p = progs[n]
            if tag & 0xF == 0:
                ok = v[2] == 0 and x[0] == p["ppaf"]
                bad_dsp += not ok
                msg = (f"DSP {p['name']}: {ticks(t)}, PPAF {x[0]:08X} (model {p['ppaf']:08X}), "
                       f"{v[2]} RAM words differ")
                if v[2]:
                    k = v[3]
                    msg += f", first RAM{k >> 6}[{k & 63}] = {x[2]:08X} (model {p['ram'][k]:08X})"
                print(msg + ("" if ok else "  <-- differs"))
                if dumps and v[2]:
                    got = struct.unpack(">256I", dumps[1024 * n:1024 * n + 1024])
                    for k in range(256):
                        if got[k] != p["ram"][k]:
                            print(f"       RAM{k >> 6}[{k & 63:2d}] {got[k]:08X}  model {p['ram'][k]:08X}")
            else:
                bad_dsp += v[0] != 0
                want = dict(p["ext"])
                msg = f"    DST/VRAM_DST: {v[0]} longwords differ"
                if v[0]:
                    msg += (f", first ext {v[1]} = {x[1]:08X} (model {want.get(v[1], 0):08X})"
                            "  <-- differs")
                print(msg + f"; IST {ist_bits(x[2])}")
        elif tag == 0x500:
            per = t / 4099 if t != NONE else 0
            print(f"DSP 4099 instructions: {ticks(t)} ({per * 8:.2f} SH-2 clocks each), "
                  f"PPAF {x[0]:08X}, IST {ist_bits(x[1])}")
        elif tag == 0x501:
            print(f"EX = 0 after {ticks(t)}: PPAF {x[0]:08X} then {x[1]:08X}, IST {ist_bits(x[2])}")
        elif tag == 0x502:
            print(f"PDA/PDD written while running: RAM0[0] {x[0]:08X}, RAM0[1] {x[1]:08X} "
                  f"(written before: 11111111 22222222; during: CAFEBABE), PPAF {x[2]:08X}")
        elif tag == 0x503:
            print(f"DSP DMA of 256: {ticks(t)}; {v[0]} PPAF reads, {v[1]} with T0; "
                  f"first with T0 {x[1]:08X}; last T0 at {ticks(x[2])}")
        elif tag == 0x600:
            print(f"DMA read from VDP2 VRAM: {ticks(t)}, IST {ist_bits(x[0])}, "
                  f"{v[2]} halfwords written, DSTA {x[2]:08X}")
        else:
            print()
    if a.check_dsp:
        n_dsp = sum(1 for i in range(count)
                    if struct.unpack(">H", log[16 + 20 * i:18 + 20 * i])[0] >> 8 == 4)
        if step != 0xFF or n_dsp != 2 * len(progs) or bad_dsp:
            sys.exit(f"scu_probe_log: FAIL: step {step:X}, {n_dsp} DSP records, "
                     f"{bad_dsp} differ from the model")
        print(f"scu_probe_log: PASS: all {len(progs)} DSP programs match the model")


if __name__ == "__main__":
    main()
