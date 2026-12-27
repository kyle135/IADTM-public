#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Checks of the ZedBoard's BOOT.BIN without a board (FEAT-084).

    zedboard_boot_check.py ps7 <ps7_init.c> <ps7_init.tcl>
        The FSBL's PS setup is register for register what tcl/ps7_program.tcl does over JTAG.
    zedboard_boot_check.py qemu <qemu-system-arm> <mtools prefix> <fsbl.elf> <BOOT.BIN> <work dir>
                                [<file>@<hexaddr> ...]
        The FSBL runs in QEMU's Zynq from a FAT32 card with BOOT.BIN: it must reach its last
        step, the bitstream as bootgen stored it must be in the DDR where the PCAP is told to read,
        every file must be in the DDR byte for byte, and ps7_post_config must have released
        the PL. Then a card without BOOT.BIN must fail. Not covered: the boot ROM (QEMU loads
        the ELF), the PL and the PCAP (qemu_pcap.c stands in for it) and the DDR's own start-up.
"""
import json
import os
import re
import socket
import struct
import subprocess
import sys
import time

DDR_TEMP = 0x0010_0000              # Where the FSBL puts the bitstream on its way to the PCAP
DONE = "No Execution Address JTAG handoff"
FAILED = "SD_INIT_FAIL"


def ps7_check(c_file, tcl_file):
    num = r"0[xX][0-9a-fA-F]+"
    kinds_c = {"WRITE": "w", "MASKWRITE": "m", "MASKPOLL": "p", "MASKDELAY": "d"}
    c, tcl = {}, {}
    text = re.sub(r"//.*|/\*.*?\*/", "", open(c_file).read())
    for m in re.finditer(r"unsigned long (ps7_\w+_\d_0)\[\] = \{(.*?)\};", text, re.S):
        c[m[1]] = [(kinds_c[k], *(int(n, 16) for n in re.findall(num, args)))
                   for k, args in re.findall(r"EMIT_(WRITE|MASKWRITE|MASKPOLL|MASKDELAY)\(([^)]*)\)", m[2])]
    kinds_t = {"mwr -force": "w", "mask_write": "m", "mask_poll": "p", "mask_delay": "d"}
    for m in re.finditer(r"^proc (ps7_\w+_\d_0) \{\} \{(.*?)^\}", open(tcl_file).read(), re.S | re.M):
        tcl[m[1]] = [(kinds_t[k], *(int(n, 16) for n in re.findall(num, args)))
                     for k, args in re.findall(r"^\s*(mwr -force|mask_write|mask_poll|mask_delay)(.*)$", m[2], re.M)]
    wanted = [f"ps7_{part}_{v}_0" for v in (1, 2, 3) for part in
              ("mio_init_data", "pll_init_data", "clock_init_data", "ddr_init_data",
               "peripherals_init_data", "post_config")]
    bad = 0
    for name in wanted:
        if not c.get(name) or not tcl.get(name):
            print(f"FAIL {name}: not found in both files")
            bad += 1
        elif c[name] != tcl[name]:
            print(f"FAIL {name}: C has {len(c[name])} steps, Tcl {len(tcl[name])}")
            for a, b in zip(c[name], tcl[name]):
                if a != b:
                    print("  first difference:", [hex(x) if isinstance(x, int) else x for x in a],
                          [hex(x) if isinstance(x, int) else x for x in b])
                    break
            bad += 1
    if bad:
        sys.exit(1)
    print(f"PASS ps7_init: {sum(len(c[n]) for n in wanted)} register steps, the same in C and Tcl")


def pl_partition(boot_bin):
    """The bitstream partition's bytes in a BOOT.BIN (the second partition header)."""
    table = struct.unpack_from("<I", boot_bin, 0x9C)[0]
    header = struct.unpack_from("<16I", boot_bin, table + 64)
    length, start, attributes = header[0], header[5], header[6]
    if (attributes >> 4) & 0xF != 2:
        sys.exit("FAIL the second partition is not a bitstream")
    return boot_bin[4 * start:4 * (start + length)]


def make_card(mtools, path, boot):
    with open(path, "wb") as f:
        f.truncate(256 << 20)       # QEMU wants a power of two
    subprocess.run([mtools + "mformat", "-i", path, "-F", "::"], check=True)
    if boot:
        subprocess.run([mtools + "mcopy", "-i", path, boot, "::BOOT.BIN"], check=True)


class Qemu:
    def __init__(self, qemu, elf, card, work, name):
        self.uart = os.path.join(work, name + ".uart.txt")
        sock = os.path.join(work, name + ".qmp")
        for f in (self.uart, sock):
            if os.path.exists(f):
                os.remove(f)
        # QMP's socket path is short (cwd = work): AF_UNIX allows about 100 characters
        self.p = subprocess.Popen(
            [qemu, "-M", "xilinx-zynq-a9,boot-mode=sd", "-m", "512M", "-kernel", os.path.abspath(elf),
             "-drive", f"file={os.path.basename(card)},if=sd,format=raw", "-display", "none", "-serial", "null",
             "-serial", f"file:{name}.uart.txt", "-qmp", f"unix:{name}.qmp,server=on,wait=off"],
            cwd=work, stdout=subprocess.DEVNULL, stderr=open(os.path.join(work, name + ".log"), "w"))
        here = os.getcwd()
        os.chdir(work)
        try:
            for _ in range(100):
                try:
                    self.s = socket.socket(socket.AF_UNIX)
                    self.s.connect(name + ".qmp")
                    break
                except OSError:
                    time.sleep(0.1)
            else:
                sys.exit("FAIL no answer from QEMU")
        finally:
            os.chdir(here)
        self.f = self.s.makefile("rw")
        self.f.readline()
        self.cmd("qmp_capabilities")

    def cmd(self, name, **args):
        self.f.write(json.dumps({"execute": name, "arguments": args}) + "\n")
        self.f.flush()
        while True:
            r = json.loads(self.f.readline())
            if "return" in r or "error" in r:
                return r.get("return")

    def text(self):
        try:
            return open(self.uart, errors="replace").read()
        except OSError:
            return ""

    def wait(self, words, seconds):
        end = time.time() + seconds
        while time.time() < end and self.p.poll() is None:
            if any(w in self.text() for w in words):
                time.sleep(0.5)     # The registers it writes after the message
                return
            time.sleep(0.2)

    def memory(self, addr, size, path):
        self.cmd("pmemsave", val=addr, size=size, filename=path)
        return open(path, "rb").read()

    def word(self, addr):
        r = self.cmd("human-monitor-command", **{"command-line": f"xp /1xw 0x{addr:x}"})
        return int(r.split(":")[1], 16)

    def close(self):
        self.p.terminate()
        self.p.wait()


def qemu_check(qemu, mtools, elf, boot, work, files):
    work = os.path.abspath(work)
    os.makedirs(work, exist_ok=True)
    card, dump = os.path.join(work, "card.img"), os.path.join(work, "dump.bin")
    bad = []

    make_card(mtools, card, boot)
    q = Qemu(qemu, elf, card, work, "boot")
    try:
        q.wait([DONE, "FAIL", "INVALID", "ERROR"], 100)
        text = q.text()
        if DONE not in text or "FAIL" in text:
            bad.append("the FSBL did not finish; its last lines:\n" + "\n".join(text.splitlines()[-12:]))
        else:
            pl = pl_partition(open(boot, "rb").read())
            if q.memory(DDR_TEMP, len(pl), dump) != pl:
                bad.append("the bitstream in the DDR differs from BOOT.BIN's")
            if f"QEMU PCAP: source 0x{DDR_TEMP:08X}, words 0x{len(pl) // 4:08X}, secure 0" not in text:
                bad.append("the PCAP was not given the bitstream's address and length")
            for arg in files:
                path, addr = arg.rsplit("@", 1)
                data = open(path, "rb").read()
                if q.memory(int(addr, 16), len(data), dump) != data:
                    bad.append(f"{os.path.basename(path)} is not at {addr}")
            shifters, resets = q.word(0xF8000900), q.word(0xF8000240)
            if shifters != 0xF or resets != 0:
                bad.append(f"PL not released: LVL_SHFTR_EN {shifters:x}, FPGA_RST_CTRL {resets:x}")
    finally:
        q.close()
    if not bad:
        print(f"PASS boot: bitstream of {len(pl)} bytes ready for the PCAP, {len(files)} DDR files, PL released")

    make_card(mtools, card, None)
    q = Qemu(qemu, elf, card, work, "empty")
    try:
        q.wait([DONE, FAILED], 60)
        text = q.text()
        if FAILED not in text or DONE in text:
            bad.append("a card without BOOT.BIN was not refused")
        else:
            print("PASS a card without BOOT.BIN is refused")
    finally:
        q.close()
    for f in (card, dump):
        if os.path.exists(f):
            os.remove(f)
    if bad:
        sys.exit("\n".join("FAIL " + b for b in bad))


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "ps7":
        ps7_check(*sys.argv[2:])
    elif len(sys.argv) >= 7 and sys.argv[1] == "qemu":
        qemu_check(*sys.argv[2:7], sys.argv[7:])
    else:
        sys.exit(__doc__)
