#!/usr/bin/env python3
#----------------------------------------------------------------------------------------
#  Copyright (c) 2026 It's All Digital to Me
#  SPDX-License-Identifier: CERN-OHL-P-2.0
#  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
#  File:        usb_ila_decode.py
#  Description: Turn an ILA capture of usbhost_zedboard (make xilinx_bit ILA=1, saved by
#               iadtm_ip/tools/run_xilinx_ila.tcl with r_dbg_chg as the qualifier) into
#               host states and USB packets for port 1 (the top socket).
#
#  Usage:       python3 sw/usb_ila_decode.py capture.csv [max_lines]
#----------------------------------------------------------------------------------------
import csv
import sys

CLOCKS_PER_MS = 48_000
PIDS = {1: "OUT", 9: "IN", 5: "SOF", 13: "SETUP", 3: "DATA0", 11: "DATA1",
        2: "ACK", 10: "NAK", 14: "STALL"}
HOST_STATES = ["DETACHED", "RESET", "RECOVER", "RUN"]
D_PLUS, D_MINUS = 2, 1


def load(path):
    """One dict per stored sample; columns are found by name, not by position."""
    with open(path, newline="") as handle:
        rows = list(csv.reader(handle))
    names = [n.split("[")[0] for n in rows[0]]
    samples = []
    for row in rows[2:]:
        s = {n: int(v, 16) for n, v in zip(names, row) if n.startswith("r_dbg_")}
        samples.append({"t": s["r_dbg_t"], "line": s["r_dbg_line"] & 3,
                        "host": s["r_dbg_oe"] & 1, "low": s["r_dbg_ls"] & 1,
                        "state": s["r_dbg_state1"], "errs": s["r_dbg_errs"]})
    return samples


def drop_glitches(samples):
    """Both wires read the same for a clock or two as they cross: not a real SE0."""
    kept = []
    for i, s in enumerate(samples):
        half_bit = 12 if s["low"] else 2
        if s["line"] in (0, 3) and i + 1 < len(samples):
            after = samples[i + 1]
            if after["t"] - s["t"] < half_bit and after["host"] == s["host"]:
                continue
        kept.append(s)
    return kept


def decode(levels, low_speed, end):
    """levels: [(time, line)] from the first K. NRZI, then bit unstuffing, then bytes."""
    bit_clocks = 32 if low_speed else 4
    bits = []
    for i, (t, _) in enumerate(levels):
        stop = levels[i + 1][0] if i + 1 < len(levels) else end
        n = round((stop - t) / bit_clocks)
        if n:
            bits += [0] + [1] * (n - 1)          # A change is a 0, each hold after it a 1
    if 1 not in bits or bits.index(1) < 3:
        return "?? no sync"
    ones, data = 1, []
    for b in bits[bits.index(1) + 1:]:
        if ones == 6:                            # Stuffed 0: drop it
            ones = 0
            continue
        data.append(b)
        ones = ones + 1 if b else 0
    octets = [sum(data[i + k] << k for k in range(8)) for i in range(0, len(data) - 7, 8)]
    if not octets or (octets[0] & 15) ^ (octets[0] >> 4) != 15:
        return "?? bad PID"
    return PIDS.get(octets[0] & 15, "?") + "  " + " ".join(f"{o:02x}" for o in octets)


def events(samples):
    out, last_state = [], None
    for s in samples:
        state = (s["state"], s["low"])
        if state != last_state:
            out.append((s["t"], f"== {HOST_STATES[s['state'] >> 4]} step {s['state'] & 15}, "
                                f"{'low' if s['low'] else 'full'} speed, {s['errs']} errors"))
            last_state = state
    samples = drop_glitches(samples)
    levels, start, driver, low = [], 0, None, 0
    previous = None
    for s in samples:
        key = (s["line"], s["host"])
        if key == previous:
            continue
        previous = key
        if levels and (s["host"] != driver or s["line"] == 0):
            who = "host  " if driver else "device"
            out.append((start, f"   {who} {decode(levels, low, s['t'])}"))
            levels = []
        driver, low = s["host"], s["low"]
        idle = D_MINUS if low else D_PLUS
        if s["line"] in (1, 2) and (levels or s["line"] != idle):
            if not levels:
                start = s["t"]
            levels.append((s["t"], s["line"]))
    return sorted(out)


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: usb_ila_decode.py capture.csv [max_lines]")
    samples = load(sys.argv[1])
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else None
    t0 = samples[0]["t"]
    for t, text in events(samples)[:limit]:
        print(f"{(t - t0) / CLOCKS_PER_MS:10.4f} ms {text}")


if __name__ == "__main__":
    main()
