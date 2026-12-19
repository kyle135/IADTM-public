#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Check what host/pcie_probe.py makes of the dump pcie_probe_tb wrote."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "host"))
import pcie_probe as pp

status, mems = pp.parse(open(sys.argv[1]).read())
text = {n: [pp.describe(p, e) for _, p, e in pp.packets(mems[n])] for n in pp.MEMS[:4]}
fc = lambda kind, p, np: [f"{kind}-P  VC0  header {p[0]}  data {p[1]}", f"{kind}-NP  VC0  header {np[0]}  data {np[1]}",
                          f"{kind}-Cpl  VC0  header infinite/0  data infinite/0"]
inf = "infinite/0"
cfg = "TLP 0: CfgRd0 to 03:00.0 register 000 from 00:00.0 tag 0  [04000001 0000000F 03000000]"
cfg_null = "TLP 1: CfgRd0 to 03:00.0 register 008 from 00:00.0 tag 1  nullified (EDB)  [04000001 0000010F 03000008]"
cpl = "TLP 0: CplD from 03:00.0 status 0 to 00:00.0 tag 0  data EE100700  [4A000001 03000004 00000000 EE100700]"
want = {
    "rx": 3 * fc("InitFC1", (32, 180), (16, inf)) + fc("InitFC2", (32, 180), (16, inf)) + [cfg, cfg_null]
          + ["DLLP cut short: 80", "UpdateFC-P  VC0  header 33  data 184"],
    "rx tlp": [cfg, cfg_null],
    "tx": 2 * fc("InitFC1", (8, 64), (8, 1)) + ["Ack 0", cpl],
    "tx tlp": [cpl],
}
bad = 0
for n in want:
    if text[n] != want[n]:
        bad += 1
        print(f"[FAIL] {n}:", *text[n], "expected:", *want[n], sep="\n    ")
if pp.mem_lengths(status) != [len(mems[n]) for n in pp.MEMS]:
    bad += 1
    print("[FAIL] memory lengths", pp.mem_lengths(status), [len(mems[n]) for n in pp.MEMS])
if bad:
    sys.exit(1)
print(f"decoder: {sum(map(len, want.values()))} packets as sent")
