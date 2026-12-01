#!/usr/bin/env python3
"""Load an NES cartridge's PRG ROM into the ML505's ZBT SRAM over JTAG and start it.

For the NES image built with the PRG ROM external (nes/Makefile NES_EXT_PRG=1). The
image's USER1 register (ml505_jtag_debug, 1064 bits; hdl/ml505_nes_top.sv) takes:
  0xA6, cfg            cfg bit 0 = run (release the console from reset)
  0xA7, block          [23:0] byte address, [31] read, then 128 data bytes
and Capture-DR returns {read-back block (1024 bits), 24'b0, flags, 0x4E}.

The script holds the console in reset, writes the whole image in 128-byte blocks,
reads every block back and compares, and only then sets run.

Usage: nes_load_prg.py PRG_HEX [--verify-only] [--sig 0xNN]
  PRG_HEX: one byte per line, as nes_ines_to_cart.py writes it
  --verify-only: read the SRAM back and compare, without writing or starting
  --sig: the image's register signature (default 0x4E, the NES image; the SMS
         image, ../sms, uses this loader with 0x53)
"""
import pathlib
import re
import subprocess
import sys
import tempfile

BOARD = pathlib.Path(__file__).resolve().parents[2]
OPENOCD = "/NAS/tools/oss-cad-suite/bin/openocd"
W = 1064
BLOCK = 128


def value(cmd, payload=0):
    return f"0x{(payload << 8) | cmd:0{W // 4}x}"


def block_scan(adr, rd, data=b""):
    payload = adr | (1 << 31 if rd else 0)
    for k, b in enumerate(data):
        payload |= b << (32 + 8 * k)
    return value(0xA7, payload)


def openocd(lines):
    with tempfile.NamedTemporaryFile("w", suffix=".tcl", delete=False) as f:
        f.write("init\nirscan xc5v.tap 0x3C2\n" + "\n".join(lines) + "\nshutdown\n")
        script = f.name
    out = subprocess.run([OPENOCD, "-f", str(BOARD / "ml505_openocd.cfg"), "-f", script],
                         capture_output=True, text=True)
    pathlib.Path(script).unlink()
    if out.returncode != 0:
        sys.exit("nes_load_prg: OpenOCD failed:\n" + out.stderr[-2000:])
    return out.stdout + out.stderr


def main():
    verify_only = "--verify-only" in sys.argv[2:]
    sig = int(sys.argv[sys.argv.index("--sig") + 1], 16) if "--sig" in sys.argv else 0x4E
    image = bytes(int(x, 16) for x in pathlib.Path(sys.argv[1]).read_text().split())
    image += bytes(-len(image) % BLOCK)
    blocks = len(image) // BLOCK
    print(f"nes_load_prg: {len(image)} bytes, {blocks} blocks")

    lines = [f"drscan xc5v.tap {W} {value(0xA6, 0)}"]                  # console in reset
    for i in range(0 if verify_only else blocks):
        lines.append(f"drscan xc5v.tap {W} {block_scan(i * BLOCK, False, image[i * BLOCK:(i + 1) * BLOCK])}")
    for i in range(blocks):                                           # read each block back
        lines.append(f"drscan xc5v.tap {W} {block_scan(i * BLOCK, True)}")
        lines.append(f"echo \"RB {i} [drscan xc5v.tap {W} {value(0x00)}]\"")
    log = openocd(lines)

    bad = 0
    found = 0
    for m in re.finditer(r"^RB (\d+) ([0-9a-fA-F]+)", log, re.M):
        i, v = int(m.group(1)), int(m.group(2), 16)
        found += 1
        if v & 0xFF != sig:
            sys.exit(f"nes_load_prg: block {i}: register signature 0x{v & 0xFF:02X}, not 0x{sig:02X} "
                     "(is the right image loaded: NES with NES_EXT_PRG=1 is 0x4E, SMS 0x53?)")
        rb = (v >> 40) & ((1 << (8 * BLOCK)) - 1)
        got = bytes((rb >> (8 * k)) & 0xFF for k in range(BLOCK))
        want = image[i * BLOCK:(i + 1) * BLOCK]
        if got != want:
            if bad < 12:
                k = next(j for j in range(BLOCK) if got[j] != want[j])
                print(f"  block {i}: byte {k} read {got[k]:02X}, wrote {want[k]:02X}; "
                      f"read {got[:8].hex()} wrote {want[:8].hex()}")
            bad += 1
    if found != blocks:
        sys.exit(f"nes_load_prg: read back {found} of {blocks} blocks")
    if bad:
        sys.exit(f"nes_load_prg: {bad} of {blocks} blocks differ; console left in reset")
    if verify_only:
        print(f"nes_load_prg: {blocks} blocks verified (console left in reset)")
        return
    openocd([f"drscan xc5v.tap {W} {value(0xA6, 1)}"])                 # run
    print(f"nes_load_prg: {blocks} blocks written and verified; console running")


if __name__ == "__main__":
    main()
