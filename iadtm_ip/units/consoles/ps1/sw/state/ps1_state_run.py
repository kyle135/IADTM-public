#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
# SPDX-License-Identifier: CERN-OHL-P-2.0
"""Run a game on from a ps1_freeze.tcl snapshot in simulation, counting the CPU's clocks.

    ps1_state_run.py --sim obj_dir_ps1_cpu_cycles/Vps1_cpu_cycles --ram x.ram --bios bios.bin \\
        --out DIR [--vram x.vram] [--frame-adr 000b9ccc --frames 3] [--cross mips-linux-gnu-] [+PLUSARG ...]

The images it writes for the run hold the BIOS and the game, and are removed afterwards; DIR keeps
log.txt and pcs.txt (clocks by address). See hvl/ps1_cpu_cycles.sv for the counts."""
import argparse, os, struct, subprocess, sys

def hexfile(data, path):
    with open(path, "w") as f:
        for (w,) in struct.iter_unpack("<I", data):
            f.write("%08x\n" % w)

ap = argparse.ArgumentParser()
for a in ("--sim", "--ram", "--bios", "--out"):
    ap.add_argument(a, required=True)
ap.add_argument("--vram")
ap.add_argument("--frame-adr", default="0")
ap.add_argument("--frames", type=int, default=0)
ap.add_argument("--max", type=int, default=6000000)
ap.add_argument("--cross", default="mips-linux-gnu-")
args, plus = ap.parse_known_args()
here = os.path.dirname(os.path.abspath(__file__))
os.makedirs(args.out, exist_ok=True)
p = lambda n: os.path.join(args.out, n)
subprocess.run([args.cross + "as", "-EL", "-mips1", here + "/ps1_restore.S", "-o", p("restore.o")], check=True)
subprocess.run([args.cross + "objcopy", "-O", "binary", "-j", ".text", p("restore.o"), p("restore.bin")], check=True)
ram = bytearray(open(args.ram, "rb").read())
bios = bytearray(open(args.bios, "rb").read())
loader = open(p("restore.bin"), "rb").read()
bios[:len(loader)] = loader
ram[0x84:0x88] = struct.pack("<I", 0x275A0C80)          # the kernel's exception vector
epc, = struct.unpack_from("<I", ram, 0xA090)
images = ("ram.hex", "ps1_trace_bios.hex", "vram.hex")
try:
    hexfile(ram, p(images[0]))
    hexfile(bios, p(images[1]))
    if args.vram:
        with open(p(images[2]), "w") as f:
            for (w,) in struct.iter_unpack("<Q", open(args.vram, "rb").read()):
                f.write("%016x\n" % w)
        plus.append("+VRAM_HEX=" + images[2])
    with open(p("log.txt"), "w") as log:
        subprocess.run([os.path.abspath(args.sim), "+RAM_HEX=ram.hex", "+SEED=1", "+AXI_MAX_WAIT=8",
                        "+AXI_BEAT_WAIT=0", "+CYC_START=%08x" % epc, "+CYC_FRAME_ADR=" + args.frame_adr,
                        "+CYC_FRAMES=%d" % args.frames, "+CYC_MAX=%d" % args.max, "+CYC_PCS=pcs.txt"] + plus,
                       cwd=args.out, stdout=log, stderr=subprocess.STDOUT)
finally:
    for n in images + ("restore.o", "restore.bin"):
        if os.path.exists(p(n)):
            os.remove(p(n))
text = open(p("log.txt")).read()
print("".join(l + "\n" for l in text.splitlines() if l.startswith("CYC")), end="")
sys.exit(0 if "CYC PASS" in text else 1)
