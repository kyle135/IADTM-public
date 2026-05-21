#!/usr/bin/env python3
"""
ft232h_jtag_finder.py — JTAG pin discovery using FT232H GPIO bitbang
=====================================================================

Hardware wiring (FT232H → JTAG 6-pin PicoBlade header on PCIe bracket):
  FT232H GND  → PCIe bracket metal  ← reference ground, NOT a JTAG pin
  FT232H D0   → JTAG header pin 1
  FT232H D1   → JTAG header pin 2
  FT232H D2   → JTAG header pin 3
  FT232H D3   → JTAG header pin 4
  FT232H D4   → JTAG header pin 5
  FT232H D5   → JTAG header pin 6

The FT232H shows up as:  ftdi://ftdi:232h/1  (Digilent USB Device)

Phase 1 — tristate all pins, observe pull states (safe, nothing driven).
           Optionally drive STABLE_LOW pins HIGH briefly to distinguish
           GND (supply, stays LOW) from TCK (pull-down, goes HIGH).

Phase 2 — smart brute-force JTAG scan.  Tries all plausible
           (TCK, TMS, TDI, TDO) permutations, looks for Xilinx IDCODE
           0x03728093 (XC7K70T) in the JTAG DR.

Usage:
  python3 ft232h_jtag_finder.py               # Phase 1 only (safe, no drive)
  python3 ft232h_jtag_finder.py --scan        # Phase 1 + Phase 2
  python3 ft232h_jtag_finder.py --gnd 0 --vcc 3 --scan
  python3 ft232h_jtag_finder.py --candidates 1 2 3 4 --scan
  python3 ft232h_jtag_finder.py --no-gnd-test --scan
  python3 ft232h_jtag_finder.py --pins 0 1 2 3 4 5  # default
"""

import argparse
import itertools
import math
import signal
import sys
import time

try:
    from pyftdi.gpio import GpioSyncController
except ImportError:
    sys.exit("pyftdi not installed.  Run:  pip3 install --user pyftdi")

FTDI_URL = "ftdi://ftdi:232h/1"

_XILINX_IDS = {
    0x03728093: "XC7K70T",   # ← target
    0x03736093: "XC7K160T",
    0x03747093: "XC7K325T",
    0x03751093: "XC7K355T",
    0x03763093: "XC7K410T",
    0x03765093: "XC7K420T",
    0x03767093: "XC7K480T",
    0x037C4093: "XC7A12T",
    0x037C8093: "XC7A15T",
    0x0362F093: "XC7A25T",
    0x037C3093: "XC7A35T",
    0x0362E093: "XC7A50T",
    0x037C2093: "XC7A75T",
    0x037C1093: "XC7A100T",
    0x037C0093: "XC7A200T",
    0x03687093: "XC7V585T",
    0x03691093: "XC7VX330T",
    0x03696093: "XC7VX415T",
    0x03697093: "XC7VX485T",
    0x03698093: "XC7VX550T",
    0x03699093: "XC7VX690T",
    0x0369E093: "XC7VX980T",
    0x0362D093: "XC7S6",
    0x03636093: "XC7S15",
    0x03637093: "XC7S25",
    0x0362C093: "XC7S50",
    0x03631093: "XC7S75",
    0x03632093: "XC7S100",
    0x03722093: "XC7Z010",
    0x03723093: "XC7Z020",
    0x03743093: "XC7Z035",
    0x03744093: "XC7Z045",
    0x03745093: "XC7Z100",
}

def _lookup_id(raw):
    return _XILINX_IDS.get(raw & 0x0FFFFFFF)


# ---------------------------------------------------------------------------
# GPIO helpers
# ---------------------------------------------------------------------------

class FT232H:
    """Thin wrapper around pyftdi GpioSyncController (sync bitbang mode).

    Synchronous mode is essential for JTAG: each write immediately triggers
    a pin-state readback, so read() reflects the real pin levels at that
    instant rather than returning stale buffered data.
    """

    def __init__(self, url=FTDI_URL):
        self._gpio = GpioSyncController()
        self._gpio.configure(url, direction=0x00)
        self._out_mask = 0x00
        self._out_val  = 0x00

    def _read_raw(self):
        """Return current 8-bit pin state.

        GpioSyncController.exchange() clocks out the output byte and
        simultaneously returns the sampled input byte.
        Re-exchanging the current output value is a safe readback.
        """
        data = self._gpio.exchange(bytes([self._out_val]))
        return data[-1] if data else 0

    def all_inputs(self):
        self._out_mask = 0x00
        self._gpio.set_direction(0xFF, 0x00)

    def set_outputs(self, pin_mask):
        """Mark pins in pin_mask as outputs (others become inputs)."""
        self._out_mask = pin_mask
        self._gpio.set_direction(0xFF, pin_mask)

    def write(self, value):
        """Drive outputs; return the simultaneously sampled pin-state byte."""
        self._out_val = value & self._out_mask
        data = self._gpio.exchange(bytes([self._out_val]))
        return data[-1] if data else 0

    def read(self):
        """Read pin state without changing outputs."""
        return self._read_raw()

    def close(self):
        try:
            self._gpio.set_direction(0xFF, 0x00)
            self._gpio.close()
        except Exception:
            pass


# ---------------------------------------------------------------------------
# Phase 1 — Passive characterisation
# ---------------------------------------------------------------------------

_SAMPLE_SECS = 0.20   # 200 ms passive window

def phase1_characterise(ft, pins, gnd_test=True, verbose=True):
    """
    Tristate all pins, sample 200 ms, classify each as:
      STABLE_HIGH  — VCC or TMS/TDI (pull-up)
      STABLE_LOW   — GND or TCK (pull-down)
      ACTIVE       — TDO or floating/toggling

    Optional GND test: briefly drives each STABLE_LOW pin HIGH for 2 ms.
      GND → stays LOW (supply plane cannot be overridden)
      TCK → goes HIGH (weak pull-down is easily overridden)

    Returns dict: {pin: {state, level, transitions, gnd_test}}
    """
    if verbose:
        print("=" * 64)
        print("PHASE 1 — Passive pin characterisation")
        print("  All D0-D5 tristated.  No signals driven.")
        print("=" * 64)

    ft.all_inputs()

    transitions = {p: 0 for p in pins}
    last_level  = {p: -1 for p in pins}
    levels_seen = {p: set() for p in pins}

    t_end = time.time() + _SAMPLE_SECS
    n_samples = 0
    while time.time() < t_end:
        dw = ft.read()
        for p in pins:
            bit = (dw >> p) & 1
            levels_seen[p].add(bit)
            if last_level[p] not in (-1, bit):
                transitions[p] += 1
            last_level[p] = bit
        n_samples += 1
        time.sleep(0.001)

    result = {}
    for p in pins:
        lv = last_level[p] if last_level[p] != -1 else 0
        tr = transitions[p]
        if len(levels_seen[p]) == 2 or tr > 4:
            state = "ACTIVE"
        elif lv == 1:
            state = "STABLE_HIGH"
        else:
            state = "STABLE_LOW"
        result[p] = {"state": state, "level": lv, "transitions": tr, "gnd_test": None}

    if verbose:
        print(f"\n  Sampled {n_samples}× over {_SAMPLE_SECS*1000:.0f} ms\n")
        print(f"  {'Pin':>5}  {'State':13}  {'Trans':>5}  Notes")
        print(f"  {'---':>5}  {'-----':13}  {'-----':>5}  -----")
        for p in pins:
            r = result[p]
            if r["state"] == "STABLE_HIGH":
                note = "← VCC (3.3 V) or TMS/TDI pull-up"
            elif r["state"] == "STABLE_LOW":
                note = "← GND (board supply) or TCK (pull-down)"
            else:
                note = f"← toggling ({r['transitions']} transitions) — TDO or unconnected"
            print(f"  D{p:<4}   {r['state']:13}  {r['transitions']:>5}  {note}")

    # --- GND identification ---
    low_pins = [p for p in pins if result[p]["state"] == "STABLE_LOW"]
    if gnd_test and low_pins:
        if verbose:
            print(f"\n  GND test — 2 ms drive-HIGH pulse on STABLE_LOW pins {low_pins}")
            print("    GND: stays LOW  |  TCK: goes HIGH")
        ft.all_inputs()
        for p in low_pins:
            pin_mask = 1 << p
            ft.set_outputs(pin_mask)
            ft.write(pin_mask)           # drive HIGH
            time.sleep(0.002)
            responded = bool((ft.read() >> p) & 1)
            ft.write(0x00)               # release
            ft.all_inputs()
            time.sleep(0.002)
            result[p]["gnd_test"] = responded
            if verbose:
                label = ("TCK — pull-down responded" if responded
                         else "GND — stayed LOW (supply)")
                print(f"    D{p}: {label}")

    if verbose:
        print()
        _print_summary(pins, result)

    return result


def _print_summary(pins, result):
    print("─" * 64)
    print("  Phase 1 Summary")
    print("─" * 64)

    high   = [p for p in pins if result[p]["state"] == "STABLE_HIGH"]
    low    = [p for p in pins if result[p]["state"] == "STABLE_LOW"]
    active = [p for p in pins if result[p]["state"] == "ACTIVE"]
    gnd    = [p for p in low if result[p]["gnd_test"] is False]

    if len(high) == len(pins) and not low and not active:
        print()
        print("  WARNING: All pins read HIGH — FT232H weak pull-ups dominating.")
        print("  Likely causes:")
        print("    1. FT232H GND not connected to board GND (PCIe bracket / chassis)")
        print("    2. JTAG header wires not making contact")
        print("    3. Board not powered (TCK pull-down only visible when VCC is present)")
        print("  → Confirm GND continuity with a multimeter before proceeding.")
        print()
    tck    = [p for p in low if result[p]["gnd_test"] is True]

    print(f"\n  STABLE_HIGH : D{high}")
    print( "    → one is VCC (3.3 V), rest are TMS/TDI pull-ups")
    print( "    → measure with multimeter (board ON) to find VCC (~3.3 V)")
    if gnd:
        print(f"\n  GND (confirmed) : D{gnd[0]}")
    if tck:
        print(f"  TCK (confirmed) : D{tck[0]}")
    if active:
        print(f"\n  ACTIVE : D{active}  → likely TDO")

    # estimate combos
    excl  = set(p for p in low if result[p].get("gnd_test") is False)
    n_low = max(len([p for p in low if p not in excl]), 1)
    n_hi  = len(high) + len(active)
    # math.perm added in 3.8; use factorial for 3.6 compat
    def _perm(n, k):
        if n < k:
            return 0
        r = 1
        for i in range(n, n - k, -1):
            r *= i
        return r
    combos = n_low * (_perm(n_hi, 3) if n_hi >= 3 else 1)
    print(f"\n  Estimated Phase 2 search space: ~{combos} combinations")
    print()
    print("  Next step:")
    print("    python3 ft232h_jtag_finder.py --scan")
    print("    python3 ft232h_jtag_finder.py --vcc N --gnd N --scan")


# ---------------------------------------------------------------------------
# Phase 2 — JTAG bit-bang scan
# ---------------------------------------------------------------------------

def _jtag_tick(ft, tck, tms, tdi, tdo, cur_out, tms_val, tdi_val):
    """One JTAG clock cycle.  Returns (tdo_bit, new_cur_out).

    JTAG timing:
      TCK↓  set TMS/TDI (setup)
      TCK↑  FPGA latches TMS/TDI
      TCK↓  FPGA drives TDO  ← read here
    """
    tck_m = 1 << tck
    tms_m = 1 << tms
    tdi_m = 1 << tdi

    out = cur_out & ~(tck_m | tms_m | tdi_m)
    if tms_val: out |= tms_m
    if tdi_val: out |= tdi_m
    ft.write(out)           # TCK low — set TMS/TDI (setup time)

    out |= tck_m
    ft.write(out)           # TCK rising edge — FPGA latches TMS/TDI

    out &= ~tck_m
    pins = ft.write(out)    # TCK falling edge — FPGA drives TDO; capture readback
    tdo_bit = (pins >> tdo) & 1

    return tdo_bit, out


def _tap_reset(ft, tck, tms, tdi, tdo):
    """Force TAP to Test-Logic-Reset (5× TMS=1)."""
    out = 0
    ft.set_outputs((1 << tck) | (1 << tms) | (1 << tdi))
    for _ in range(5):
        _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, tms_val=1, tdi_val=1)


def _read_idcode(ft, tck, tms, tdi, tdo):
    """
    Navigate TAP: TLR→RTI→Select-DR→Capture-DR→Shift-DR, clock 32 bits.
    Returns raw 32-bit IDCODE.
    """
    out = 0
    _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, 0, 1)  # → Run-Test/Idle
    _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, 1, 1)  # → Select-DR-Scan
    _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, 0, 1)  # → Capture-DR
    _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, 0, 1)  # → Shift-DR

    idcode = 0
    for bit in range(32):
        tms_val = 1 if bit == 31 else 0
        tdo_bit, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, tms_val, 1)
        idcode |= tdo_bit << bit

    _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, 1, 1)  # Exit1→Update-DR
    _, out = _jtag_tick(ft, tck, tms, tdi, tdo, out, 0, 1)  # → RTI
    return idcode


def _build_combos(phase1, all_pins, vcc_pin, gnd_pin, explicit):
    if explicit is not None:
        return list(itertools.permutations(explicit, 4))

    excl = set()
    if vcc_pin is not None:
        excl.add(vcc_pin)
    if gnd_pin is not None:
        excl.add(gnd_pin)
    if phase1:
        excl.update(p for p in all_pins
                    if phase1.get(p, {}).get("gnd_test") is False)

    if phase1 is None:
        cands = [p for p in all_pins if p not in excl]
        return list(itertools.permutations(cands, 4))

    low    = [p for p in all_pins if p not in excl
              and phase1.get(p, {}).get("state") == "STABLE_LOW"]
    high   = [p for p in all_pins if p not in excl
              and phase1.get(p, {}).get("state") == "STABLE_HIGH"]
    active = [p for p in all_pins if p not in excl
              and phase1.get(p, {}).get("state") == "ACTIVE"]

    combos = []
    if low and high:
        tdo_pool = active if active else high
        for tck in low:
            for tdo in tdo_pool:
                rem = [p for p in high if p != tdo]
                for tms, tdi in itertools.permutations(rem, 2):
                    combos.append((tck, tms, tdi, tdo))
        # also try TDO from HIGH if active pool was used
        if tdo_pool is not high:
            for tck in low:
                for tdo in high:
                    rem = [p for p in high if p != tdo]
                    for tms, tdi in itertools.permutations(rem, 2):
                        c = (tck, tms, tdi, tdo)
                        if c not in combos:
                            combos.append(c)
    else:
        cands = [p for p in all_pins if p not in excl]
        combos = list(itertools.permutations(cands, 4))

    return combos


def phase2_scan(ft, combos, raw=False):
    total = len(combos)
    print("=" * 64)
    print("PHASE 2 — Smart JTAG scan")
    print(f"  Trying {total} (TCK, TMS, TDI, TDO) combinations.")
    if raw:
        print("  [--raw] showing IDCODE for every combination.")
    print("=" * 64)

    found = []
    for n, (tck, tms, tdi, tdo) in enumerate(combos):
        print(f"  [{n+1:>3}/{total}]  TCK=D{tck} TMS=D{tms} TDI=D{tdi} TDO=D{tdo} ...",
              end=" ", flush=True)
        try:
            _tap_reset(ft, tck, tms, tdi, tdo)
            idcode = _read_idcode(ft, tck, tms, tdi, tdo)
            name = _lookup_id(idcode)
            if name:
                print(f"FOUND!  IDCODE=0x{idcode:08X}  →  {name}")
                found.append((tck, tms, tdi, tdo, idcode, name))
            elif idcode not in (0x00000000, 0xFFFFFFFF):
                mfr = (idcode >> 1) & 0x7FF
                print(f"unknown IDCODE=0x{idcode:08X} (mfr=0x{mfr:03X})")
            elif raw:
                print(f"0x{idcode:08X}")
            else:
                print("—")
        except Exception as exc:
            print(f"error: {exc}")
        finally:
            ft.all_inputs()   # release all pins after each attempt

    return found


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pins", type=int, nargs="+", default=list(range(6)),
                    metavar="N", help="FT232H D-pins connected to header (default: 0-5)")
    ap.add_argument("--scan", action="store_true",
                    help="Run Phase 2 JTAG scan after Phase 1")
    ap.add_argument("--vcc", type=int, default=None, metavar="N",
                    help="Known VCC pin — exclude from scan")
    ap.add_argument("--gnd", type=int, default=None, metavar="N",
                    help="Known GND pin — exclude from scan")
    ap.add_argument("--no-gnd-test", action="store_true",
                    help="Skip the drive-high GND identification pulse")
    ap.add_argument("--candidates", type=int, nargs="+", default=None,
                    metavar="N", help="Explicit pin list for Phase 2 scan (4 pins)")
    ap.add_argument("--url", default=FTDI_URL, metavar="URL",
                    help=f"pyftdi device URL (default: {FTDI_URL})")
    ap.add_argument("--raw", action="store_true",
                    help="Print raw IDCODE hex for every combination (diagnostic)")
    args = ap.parse_args()

    if len(args.pins) < 4:
        print(f"WARNING: only {len(args.pins)} pins specified (need 4 for scan).",
              file=sys.stderr)

    print(f"\nOpening FT232H at {args.url}")
    ft = None
    try:
        ft = FT232H(args.url)
    except Exception as exc:
        sys.exit(f"Cannot open FT232H: {exc}\n"
                 f"Check USB connection and run:\n"
                 f"  python3 -c \"from pyftdi.ftdi import Ftdi; Ftdi.show_devices()\"")

    # Release device cleanly on Ctrl-C
    def _sigint(sig, frame):
        print("\nInterrupted — releasing FT232H.", file=sys.stderr)
        if ft:
            ft.close()
        sys.exit(1)
    signal.signal(signal.SIGINT, _sigint)

    try:
        phase1 = phase1_characterise(
            ft, args.pins,
            gnd_test=not args.no_gnd_test,
            verbose=True,
        )

        if not args.scan:
            return

        combos = _build_combos(phase1, args.pins, args.vcc, args.gnd,
                               args.candidates)
        found = phase2_scan(ft, combos, raw=args.raw)

        print()
        print("=" * 64)
        if found:
            print("RESULT — JTAG pinout confirmed:")
            for tck, tms, tdi, tdo, idcode, name in found:
                print(f"  Device : {name}  (IDCODE 0x{idcode:08X})")
                print(f"  TCK    : D{tck}")
                print(f"  TMS    : D{tms}")
                print(f"  TDI    : D{tdi}")
                print(f"  TDO    : D{tdo}")
                if args.vcc is not None:
                    print(f"  VCC    : D{args.vcc}  (user-supplied)")
                if args.gnd is not None:
                    print(f"  GND    : D{args.gnd}  (user-supplied)")
                gnd_pins = [p for p in args.pins
                            if phase1.get(p, {}).get("gnd_test") is False]
                if gnd_pins:
                    print(f"  GND    : D{gnd_pins[0]}  (Phase 1 confirmed)")
        else:
            print("No Xilinx device found.")
            print("Check wiring: FT232H D0-D5 → all 6 header pins, GND → bracket.")
            print("If the board is not powered, power it up first.")
        print("=" * 64)
    finally:
        if ft:
            ft.close()


if __name__ == "__main__":
    main()
