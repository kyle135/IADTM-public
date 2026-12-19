#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Read pcie_probe on the ML505 (JTAG USER2 and USER3) and print what the link did (HW-031).

Usage: pcie_probe.py [--clear] [--save FILE] [--load FILE] [--all]
  --clear  empty the probe's memories and exit, to catch what happens next
  --save   keep the raw dump (attach it to the issue)
  --load   decode a saved dump instead of reading the board
  --all    print every packet (repeated flow-control packets are folded otherwise)
"""
import argparse
import os
import re
import subprocess
import sys
import zlib

BOARD = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
OPENOCD = "/NAS/tools/oss-cad-suite/bin/openocd"
WORDS, MEMS = 56, ("rx", "rx tlp", "tx", "tx tlp", "log")
# L0LTSSMSTATE as Xilinx's core names the values it uses (pcie_blk_cf.v, prod_fixes.v);
# the rest are printed as numbers.
LTSSM = {2: "Polling", 3: "Configuration", 4: "L0", 5: "L0s", 6: "L1", 12: "Recovery"}
LIVE = ("clock lock", "no hot reset", "link reset_n", "MAC reset_n", "NV reset_n", "mgmt reset_n",
        "user reset_n", "user cfg reset_n", "PLL lock", "GTP reset done", "board reset_n", "rx electrical idle",
        "tx electrical idle", "link training", "rx aligned", "first config write seen")
STATS = ("DLLPs", "ordered sets", "TLPs", "configuration TLPs", "other configuration TLPs")
KINDS = ("Ack", "Nak", "InitFC1", "InitFC2", "UpdateFC", "other DLLP", "TLP", "nullified TLP", "broken packet")
CREDIT = ("PH", "NPH", "CplH", "PD", "NPD", "CplD")
SAMPLED = {0x08, 0x0C, 0x10, 0x14, 0x20, 0x24, 0x28, 0x2C, 0x30, 0x34, 0x40, 0x44, 0x4C, 0x60, 0x64, 0x68, 0x6C}


def openocd(commands):
    out = subprocess.run([OPENOCD, "-f", "ml505_openocd.cfg", "-c", f"init; {commands}; shutdown"],
                         cwd=BOARD, capture_output=True, text=True, timeout=300)
    return out.stdout + out.stderr


def read_status():
    text = openocd(f'irscan xc5v.tap 0x3C3; puts "STATUS [drscan xc5v.tap {32 * WORDS} 0]"')
    m = re.search(r"STATUS ([0-9a-fA-F]+)", text)
    if not m:
        sys.exit("no scan result:\n" + text)
    return int(m.group(1), 16)


def mem_lengths(status):
    w = lambda n: (status >> (32 * n)) & 0xFFFFFFFF
    return [w(31) & 0xFFFF, w(31) >> 16, w(41) & 0xFFFF, w(41) >> 16, min(w(3) >> 16, 512)]


def read_board():
    """One dump, as text: a STATUS line and an ENTRY line per memory entry in use."""
    status = read_status()
    if status & 0xFFFFFFFF != 0xB7E10001:
        sys.exit(f"signature {status & 0xFFFFFFFF:08X}, expected B7E10001: is pcie_only.bit loaded?")
    # Each scan selects an entry (address, then 0xA7) and returns the one selected before.
    tcl = ["irscan xc5v.tap 0x3E2"]
    for mem, n in enumerate(mem_lengths(status)):
        if n:
            tcl.append(f"drscan xc5v.tap 88 {(mem << 20) | 0xA7}")
            tcl.append(f"for {{set i 1}} {{$i <= {n}}} {{incr i}} {{ runtest 8; "
                       f'puts "ENTRY [drscan xc5v.tap 88 [expr {{({mem} << 20) | (($i & 0xFFF) << 8) | 0xA7}}]]" }}')
    text = openocd("; ".join(tcl)) if len(tcl) > 1 else ""
    return f"STATUS {status:0{8 * WORDS}x}\n" + "\n".join(re.findall(r"ENTRY [0-9a-fA-F]+", text)) + "\n"


def parse(text):
    status = int(re.search(r"STATUS ([0-9a-fA-F]+)", text).group(1), 16)
    mems = {name: {} for name in MEMS}
    for e in re.findall(r"ENTRY ([0-9a-fA-F]+)", text):
        v = int(e, 16)
        adr = v >> 72
        mems[MEMS[(adr >> 12) & 7]][adr & 0xFFF] = v & ((1 << 72) - 1)
    return status, mems


def packets(mem):
    """[(cycle, bytes, end symbol)] from a packet memory; the end is None if it was cut."""
    out, cur, start, base, last = [], None, 0, 0, 0
    for n in sorted(mem):
        v = mem[n]
        k, d, t = (v >> 35) & 1, (v >> 27) & 0xFF, v & 0x7FFFFFF
        if t < last:
            base += 1 << 27
        last = t
        if k and d in (0x5C, 0xFB):
            if cur is not None:
                out.append((start, cur, None))
            cur, start = bytearray([d]), base + t
        elif cur is not None and k and d in (0xFD, 0xFE):
            out.append((start, cur, d))
            cur = None
        elif cur is not None:
            cur.append(d)
    if cur is not None:
        out.append((start, cur, None))
    return out


def dllp_crc(data):
    crc = 0xFFFF                                # x^16+x^12+x^3+x+1, bit 0 of each byte first
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ (0xD008 if crc & 1 else 0)
    return (crc ^ 0xFFFF).to_bytes(2, "little")


def describe_dllp(p):
    if len(p) != 7:
        return f"DLLP of {len(p) + 1} symbols (8 expected): {p.hex(' ')}"
    t, a, b, c = p[1:5]
    bad = "" if bytes(p[5:7]) == dllp_crc(p[1:5]) else "  BAD CRC"
    hi = t >> 4
    if hi in (4, 5, 6, 0xC, 0xD, 0xE, 8, 9, 0xA):
        kind = {4: "InitFC1", 0xC: "InitFC2", 8: "UpdateFC"}[hi & 0xC]
        hdr, data = ((a & 0x3F) << 2) | (b >> 6), ((b & 0xF) << 8) | c
        return f"{kind}-{('P', 'NP', 'Cpl')[hi & 3]}  VC{t & 7}  header {hdr or 'infinite/0'}  data {data or 'infinite/0'}{bad}"
    if t in (0x00, 0x10):
        return f"{'Ack' if t == 0 else 'Nak'} {((b & 0xF) << 8) | c}{bad}"
    return f"DLLP type {t:02X}: {p[1:5].hex(' ')}{bad}"


def describe_tlp(p, end):
    body = bytes(p[1:])
    if len(body) < 18:
        return f"TLP cut short: {body.hex(' ')}"
    seq = int.from_bytes(body[:2], "big") & 0xFFF
    tlp, lcrc = body[2:-4], body[-4:]
    crc = zlib.crc32(body[:-4]).to_bytes(4, "little")
    note = "" if lcrc == crc else "  BAD LCRC"
    if end == 0xFE:
        note = "  nullified (EDB)"
    elif end is None:
        note = "  cut short"
    h = [int.from_bytes(tlp[i:i + 4], "big") for i in range(0, len(tlp) - 3, 4)]
    fmt, typ = h[0] >> 29, (h[0] >> 24) & 0x1F
    ids = lambda v: f"{v >> 8:02x}:{(v >> 3) & 0x1F:02x}.{v & 7}"
    payload = h[4 if fmt & 1 else 3:]
    if typ in (4, 5):
        reg = h[2] & 0xFFC
        what = f"Cfg{'Wr' if fmt & 2 else 'Rd'}{typ - 4} to {ids(h[2] >> 16)} register {reg:03X} from {ids(h[1] >> 16)} tag {(h[1] >> 8) & 0xFF}"
    elif typ == 0x0A:
        what = f"Cpl{'D' if fmt & 2 else ''} from {ids(h[1] >> 16)} status {(h[1] >> 13) & 7} to {ids(h[2] >> 16)} tag {(h[2] >> 8) & 0xFF}"
    elif typ & 0x18 == 0x10:
        code = h[1] & 0xFF
        name = {0x50: "Set_Slot_Power_Limit", 0x19: "PME_Turn_Off", 0x7E: "vendor 0", 0x7F: "vendor 1"}.get(code, "")
        what = f"Message {code:02X} {name} from {ids(h[1] >> 16)}"
    elif typ in (0, 1):
        adr = (h[2] << 32 | h[3]) if fmt & 1 else h[2]
        what = f"Mem{'Wr' if fmt & 2 else 'Rd'} {adr & ~3:X} length {h[0] & 0x3FF} from {ids(h[1] >> 16)} tag {(h[1] >> 8) & 0xFF}"
    elif typ == 2:
        what = f"IO{'Wr' if fmt & 2 else 'Rd'} {h[2] & ~3:X} from {ids(h[1] >> 16)}"
    else:
        what = f"TLP fmt {fmt} type {typ:02X}"
    data = f"  data {' '.join(f'{v:08X}' for v in payload[:8])}" if fmt & 2 and payload else ""
    return f"TLP {seq}: {what}{data}{note}  [{' '.join(f'{v:08X}' for v in h[:4])}]"


def describe(p, end):
    if p[0] == 0xFB:
        return describe_tlp(p, end)
    return describe_dllp(p) if end == 0xFD else f"DLLP cut short: {p[1:].hex(' ')}"


def print_stream(title, streams, show_all):
    """Packets of several memories in time order; runs of packets already seen are folded."""
    items = sorted((t, way, describe(p, e)) for way, mem in streams for t, p, e in packets(mem))
    print(f"\n{title}: {len(items)} packets")
    if not items:
        return
    t0, seen, folded = items[0][0], {}, 0
    for t, way, text in items:
        seen[way, text] = seen.get((way, text), 0) + 1
        if not show_all and text.startswith(("Init", "Update")) and seen[way, text] > 2:
            folded += 1
            continue
        if folded:
            print(f"                    ... {folded} repeats")
            folded = 0
        print(f"  {(t - t0) * 0.004:13.3f} us  {way}  {text}")
    if folded:
        print(f"                    ... {folded} repeats")


def report(status, mems, show_all=False):
    w = lambda n: (status >> (32 * n)) & 0xFFFFFFFF
    live, state = w(1), w(2)
    name = lambda s: LTSSM.get(s, f"state {s}")
    print(f"link: {name((live >> 16) & 15)}, MAC link {'up' if live >> 20 & 1 else 'down'}, came up {w(3) & 0xFFFF} times, "
          f"{w(3) >> 16} state changes")
    print(f"      DL up/down {state >> 8 & 0xFF:02X}  VC status {state >> 16 & 0xFF:02X}  "
          f"transaction layer status {state >> 24:02X}  DLL error vector {state & 0x7F:02X}")
    print("      " + ", ".join(f"{n} {live >> i & 1}" for i, n in enumerate(LIVE)))
    print("\nhard block's counts            received   transmitted")
    for i, n in enumerate(STATS):
        print(f"  {n:26s} {w(4 + 2 * i):10d}    {w(5 + 2 * i):10d}")
    print("  DLL error vector bits 0-6, in cycles: " + " ".join(str(w(14 + i)) for i in range(7)) + f"; MAC receiver errors {w(21)}")
    print("\nseen on the lane               received   transmitted")
    for i, n in enumerate(KINDS):
        print(f"  {n:26s} {w(22 + i):10d}    {w(32 + i):10d}")
    print("\ncredits (hard block)   " + "".join(f"{c:>7s}" for c in CREDIT))
    raw = status >> (32 * 42)
    for kind, label in enumerate(("transmit consumed", "transmit limit", "receive allocated", "received")):
        cells = [f"{raw >> (12 * (8 * kind + ch)) & 0xFFF:7d}" if (kind << 5 | ch << 2) in SAMPLED else "      -" for ch in range(6)]
        print(f"  {label:20s} " + "".join(cells))
    print("  (read by the core only while it reports the link up; zeros otherwise)")

    log = sorted((v & (1 << 40) - 1, v >> 40) for v in mems["log"].values())
    print(f"\nstate changes: {len(log)} kept")
    for n, (t, s) in enumerate(log):
        if not show_all and 60 <= n < len(log) - 20:
            if n == 60:
                print(f"  ... {len(log) - 80} more (--all)")
            continue
        print(f"  {t * 0.004:15.3f} us  {name(s & 15):13s}  MAC up {s >> 28 & 1}  DL {s >> 4 & 0xFF:02X}  VC {s >> 12 & 0xFF:02X}  "
              f"TL {s >> 20 & 0xFF:02X}  clock lock {s >> 29 & 1}  hot reset {1 - (s >> 30 & 1)}  link reset {1 - (s >> 31 & 1)}")
    print_stream("from the latest link-up", (("rx", mems["rx"]), ("tx", mems["tx"])), show_all)
    print_stream("TLPs only", (("rx", mems["rx tlp"]), ("tx", mems["tx tlp"])), show_all)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--clear", action="store_true")
    ap.add_argument("--save")
    ap.add_argument("--load")
    ap.add_argument("--all", action="store_true")
    a = ap.parse_args()
    if a.clear:
        openocd(f"irscan xc5v.tap 0x3E2; drscan xc5v.tap 88 {0xA5}")
        return
    text = open(a.load).read() if a.load else read_board()
    if a.save:
        with open(a.save, "w") as f:
            f.write(text)
    status, mems = parse(text)
    for n, (name, want) in enumerate(zip(MEMS, mem_lengths(status))):
        if len(mems[name]) < want:
            print(f"warning: {len(mems[name])} of {want} entries read from the {name} memory")
    report(status, mems, a.all)


if __name__ == "__main__":
    main()
