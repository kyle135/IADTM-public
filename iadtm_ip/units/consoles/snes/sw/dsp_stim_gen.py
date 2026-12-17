#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Random S-DSP stimulus for hvl/snes_dsp_ref_tb.sv and sw/dsp_ref.cpp.

Usage: dsp_stim_gen.py SEED SAMPLES > stim.txt

Text format, one record per line (all values hex):
  M <adr> <byte>      RAM byte before the run
  W <clock> <reg> <d> register write just before DSP clock <clock> runs
  E <clocks>          run length in DSP clocks (last line)

Register writes are at most one per clock, as from the SPC700. DIR stays below $FF and the
echo region below $FF00: past the top of RAM the reference reads out of bounds, where the
hardware wraps, so that case can't be compared.
"""
import random
import sys

CLOCKS_PER_SAMPLE = 32
DIR_PAGE_RANGE = (0x02, 0x10)
ESA_RANGE = (0x80, 0xE0)
SRC_COUNT = 16
BRR_BLOCK = 9
SAMPLE_AREA = (0x1000, 0x7000)


def make_ram(rng):
    """Sparse RAM: a directory per candidate page and BRR data with random headers."""
    ram = {}
    # Random BRR blocks: every shift (including the invalid ones) and every filter.
    adr = SAMPLE_AREA[0]
    starts = []
    while adr < SAMPLE_AREA[1] and len(starts) < SRC_COUNT:
        starts.append(adr)
        # Some samples are full scale and negative: interpolation then wraps at 16 bits.
        full_scale = rng.random() < 0.25
        for _ in range(rng.randint(1, 12)):
            shift = rng.choice([0, 3, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15])
            header = (shift << 4) | (rng.randint(0, 3) << 2)
            ram[adr] = 0xC0 if full_scale else header
            for i in range(1, BRR_BLOCK):
                ram[adr + i] = 0x88 if full_scale else rng.randint(0, 255)
            adr += BRR_BLOCK
        # End the sample: loop, or end without a loop (immediate silence).
        ram[adr - BRR_BLOCK] |= rng.choice([1, 3])
    for page in range(DIR_PAGE_RANGE[0], DIR_PAGE_RANGE[1]):
        base = page << 8
        for i in range(SRC_COUNT):
            start = rng.choice(starts)
            loop = rng.choice(starts)
            ram[base + i * 4 + 0] = start & 0xFF
            ram[base + i * 4 + 1] = start >> 8
            ram[base + i * 4 + 2] = loop & 0xFF
            ram[base + i * 4 + 3] = loop >> 8
    return ram


def setup_writes(rng):
    """Registers before the voices start, so the first samples are already interesting."""
    w = []
    w.append((0x6C, 0x20 | rng.randint(0, 31)))     # Reset off, unmuted, echo writes off
    w.append((0x5D, rng.randint(*DIR_PAGE_RANGE) - 1))
    w.append((0x0C, 0x7F))
    w.append((0x1C, 0x7F))
    w.append((0x6D, rng.randint(*ESA_RANGE)))
    w.append((0x7D, rng.randint(0, 4)))
    for v in range(8):
        base = v << 4
        w.append((base + 0, rng.randint(0, 255)))
        w.append((base + 1, rng.randint(0, 255)))
        w.append((base + 2, rng.randint(0, 255)))
        w.append((base + 3, rng.randint(0, 0x3F)))
        w.append((base + 4, rng.randint(0, SRC_COUNT - 1)))
        w.append((base + 5, rng.randint(0, 255)))
        w.append((base + 6, rng.randint(0, 255)))
        w.append((base + 7, rng.randint(0, 255)))
    return w


def random_write(rng):
    """One register write during the run, weighted to what changes the sound."""
    kind = rng.random()
    v = rng.randint(0, 7) << 4
    if kind < 0.25:
        return (0x4C, rng.randint(0, 255))          # KON
    if kind < 0.33:
        return (0x5C, rng.choice([0, rng.randint(0, 255)]))  # KOFF
    if kind < 0.50:
        return (v + rng.randint(0, 7), rng.randint(0, 255))  # Voice registers
    if kind < 0.60:
        # GAIN falling or on the bent line, often fast, so levels cross zero and the bend.
        adsr_off = rng.random() < 0.3
        if adsr_off:
            return (v + 5, rng.randint(0, 0x7F))
        return (v + 7, rng.choice([0x80, 0xE0]) | rng.choice([0x1F, 0x1E, 0x1C, rng.randint(0, 31)]))
    if kind < 0.70:
        return ((rng.randint(0, 7) << 4) | 0xF, rng.randint(0, 255))  # FIR
    if kind < 0.74:
        # FLG: mostly leave reset off; echo writes on or off, every noise rate.
        reset = 0x80 if rng.random() < 0.05 else 0
        mute = 0x40 if rng.random() < 0.10 else 0
        return (0x6C, reset | mute | (rng.randint(0, 1) << 5) | rng.randint(0, 31))
    if kind < 0.82:
        return (rng.choice([0x2D, 0x3D, 0x4D]), rng.randint(0, 255))  # PMON, NON, EON
    if kind < 0.90:
        return (rng.choice([0x0C, 0x1C, 0x2C, 0x3C, 0x0D]), rng.randint(0, 255))  # Volumes, EFB
    if kind < 0.93:
        return (0x5D, rng.randint(*DIR_PAGE_RANGE) - 1)  # DIR
    if kind < 0.95:
        return (0x6D, rng.randint(*ESA_RANGE))      # ESA
    if kind < 0.97:
        return (0x7D, rng.randint(0, 15))           # EDL
    if kind < 0.985:
        return (0x7C, rng.randint(0, 255))          # ENDX: clears
    return (v + rng.choice([8, 9]), rng.randint(0, 255))  # ENVX, OUTX latches


def main():
    seed = int(sys.argv[1])
    samples = int(sys.argv[2])
    rng = random.Random(seed)
    ram = make_ram(rng)
    for adr in sorted(ram):
        print(f"M {adr:04x} {ram[adr]:02x}")

    clocks = samples * CLOCKS_PER_SAMPLE
    clock = 0
    for reg, data in setup_writes(rng):
        print(f"W {clock:x} {reg:02x} {data:02x}")
        clock += 1
    # Start every voice once the setup is in.
    print(f"W {clock:x} 4c ff")
    clock += 64
    while clock < clocks:
        reg, data = random_write(rng)
        print(f"W {clock:x} {reg:02x} {data:02x}")
        clock += rng.randint(1, 400)
    print(f"E {clocks:x}")


if __name__ == "__main__":
    main()
