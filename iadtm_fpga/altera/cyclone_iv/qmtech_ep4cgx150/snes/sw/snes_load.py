#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Send a SNES cartridge image to the board over the CP2102 UART (snes_uart_loader).

Usage: snes_load.py ROM.sfc --port /dev/ttyUSB0 [--baud 921600] [--lorom | --hirom]
       snes_load.py ROM.sfc --out STREAM.bin [--lorom | --hirom]

The image may have a 512-byte copier header, which is dropped. LoROM or HiROM is taken from
whichever internal header ($7FC0 or $FFC0) has a checksum and complement that agree, and a map
mode byte that fits it; --lorom or --hirom overrides that. A size that is not a power of two
is padded the way the cartridge's address lines would repeat it: a 3 MB ROM becomes its
first 2 MB, then its last 1 MB twice. The SRAM size comes from the header.

Sent: "SNES", mode (bit 0 HiROM), log2 of the padded size, the SRAM code, then the ROM.
The board answers "K" and the 8-bit sum of the ROM bytes, which this checks, or "E" for a
header it refuses. With --out the same bytes go to a file instead, for the board bench.
The serial port needs pyserial.
"""
import argparse
import sys

MIN_LOG2 = 15
MAX_LOG2 = 22


def header_score(rom, base, hirom):
    """How much the header at base looks real: checksum pair, map mode, a printable name."""
    if base + 0x40 > len(rom):
        return -1
    score = 0
    cpl = rom[base + 0x1C] | rom[base + 0x1D] << 8
    chk = rom[base + 0x1E] | rom[base + 0x1F] << 8
    if cpl ^ chk == 0xFFFF:
        score += 4
    mode = rom[base + 0x15]
    if (mode & 0xE0) == 0x20 and (mode & 0x01) == int(hirom):
        score += 2
    if all(0x20 <= c < 0x7F for c in rom[base:base + 21]):
        score += 1
    return score


def pad(rom):
    """Up to a power of two, repeating the part above the largest power of two that fits."""
    size = 1 << max(MIN_LOG2, (len(rom) - 1).bit_length())
    if len(rom) == size:
        return rom
    low = 1 << (len(rom).bit_length() - 1)
    if len(rom) == low:
        return rom * (size // low)
    rest = pad(rom[low:])
    while len(rest) < size - low:
        rest = rest + rest
    return rom[:low] + rest[:size - low]


def stream(path, force_hirom=None):
    rom = open(path, "rb").read()
    if len(rom) % 1024 == 512:
        rom = rom[512:]
    if not rom or len(rom) > 1 << MAX_LOG2:
        sys.exit(f"{path}: {len(rom)} bytes; 1 to {1 << MAX_LOG2} fit")
    if force_hirom is None:
        hirom = header_score(rom, 0xFFC0, True) > header_score(rom, 0x7FC0, False)
    else:
        hirom = force_hirom
    base = 0xFFC0 if hirom else 0x7FC0
    sram = rom[base + 0x18] if base + 0x18 < len(rom) else 0
    if sram > 7:
        sram = 0
    data = pad(rom)
    log2 = len(data).bit_length() - 1
    print(f"{path}: {len(rom)} bytes, sent as {len(data)}, {'HiROM' if hirom else 'LoROM'}, "
          f"SRAM {(1024 << sram) if sram else 0} bytes", file=sys.stderr)
    return b"SNES" + bytes((int(hirom), log2, sram)) + data, sum(data) & 0xFF


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("rom")
    ap.add_argument("--port")
    ap.add_argument("--baud", type=int, default=921600)
    ap.add_argument("--out")
    group = ap.add_mutually_exclusive_group()
    group.add_argument("--lorom", action="store_const", const=False, dest="hirom")
    group.add_argument("--hirom", action="store_const", const=True, dest="hirom")
    args = ap.parse_args()
    data, total = stream(args.rom, args.hirom)
    if args.out:
        open(args.out, "wb").write(data)
        print(f"{args.out}: {len(data)} bytes, ROM sum {total:02X}", file=sys.stderr)
        return
    if not args.port:
        sys.exit("need --port or --out")
    import serial                                        # pyserial
    with serial.Serial(args.port, args.baud, timeout=5) as port:
        port.reset_input_buffer()
        port.write(data)
        port.flush()
        reply = port.read(2)
    if reply[:1] == b"E":
        sys.exit("the board refused the header")
    if len(reply) != 2 or reply[:1] != b"K":
        sys.exit(f"no answer from the board (got {reply!r})")
    if reply[1] != total:
        sys.exit(f"the board summed {reply[1]:02X}, sent {total:02X}: resend")
    print("loaded", file=sys.stderr)


if __name__ == "__main__":
    main()
