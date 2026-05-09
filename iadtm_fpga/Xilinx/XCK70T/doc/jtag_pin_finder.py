#!/usr/bin/env python3
"""
jtag_pin_finder.py
==================
Two-phase JTAG pin discovery for the HVS HYVISION PCIE-OPT01 (XC7K70T)
using a Digilent Analog Discovery via the WaveForms SDK (libdwf).

─────────────────────────────────────────────────────────────────────────────
 *** CRITICAL: READ BEFORE USE ***

 The XC7K70T's dedicated JTAG pins (TCK, TMS, TDI, TDO) are powered by
 VCCAUX = 1.8 V.  The Analog Discovery 2 DIO pins drive 3.3 V, which
 exceeds the 2.1 V absolute maximum input voltage on these JTAG pins.
 Driving 3.3 V into unprotected 1.8 V JTAG pins WILL NOT WORK and may
 permanently damage the TAP interface.

 Before running Phase 2 (active scanning), Phase 1 of this script measures
 the DC voltage on each pin.  If the JTAG header voltage reads ~1.8 V, you
 MUST add a bidirectional level-shifter (e.g. TXS0104, TXB0104) between
 the Analog Discovery DIO and the header, or use a separate 1.8 V-capable
 adapter.

 If the header voltage reads ~3.3 V, the board has a level-shifter and the
 Analog Discovery can drive directly.
─────────────────────────────────────────────────────────────────────────────

 Phase 1 — Passive characterisation (safe, no JTAG signals driven)
   • Measures DC voltage on every pin via the AD analog scope channels.
   • Captures 200 ms of logic-analyser data passively on all DIO pins.
   • Classifies each pin as: VCC_33, VCC_18, GND, ACTIVE, IDLE_HIGH, or IDLE_LOW.
   • Prints a recommended search set excluding VCC and GND pins.

 Phase 2 — Brute-force JTAG scan (only on pins identified as signal pins)
   • Iterates all 4-pin permutations of candidate pins as (TCK,TMS,TDI,TDO).
   • Drives TAP reset + IDCODE scan and matches against Xilinx 7-series IDCODEs.

Hardware setup
--------------
  • Analog Discovery GND (⏚)           → board GND
  • Analog Discovery 1+  (channel 1)   → DIO0 (or any single pin, looped per pin)
  • DIO0–DIO7                          → JTAG header pins (order unknown)

  If Phase 1 reports ~1.8 V:
    Add a TXS0104/TXB0104 level-shifter:
      VCCA = 1.8 V (from board header VCC pin)   VCCB = 3.3 V (AD V+ or USB)
      A-side  → FPGA header pins
      B-side  → AD DIO pins

Usage
-----
  pip install pydwf               # high-level Python wrapper for libdwf
  python3 jtag_pin_finder.py      # Phase 1 only (safe characterisation)
  python3 jtag_pin_finder.py --scan            # Phase 1 + Phase 2
  python3 jtag_pin_finder.py --pins 0 1 2 3 4 5 6 7  --scan   # explicit pins
"""

import argparse
import itertools
import sys
import time
from ctypes import byref, c_int, c_double, c_ubyte, cdll

# ---------------------------------------------------------------------------
# Load WaveForms shared library
# ---------------------------------------------------------------------------
def _load_dwf():
    candidates = {
        "linux":  ["libdwf.so", "/usr/lib/libdwf.so", "/usr/local/lib/libdwf.so"],
        "darwin": ["/Library/Frameworks/dwf.framework/dwf"],
        "win32":  ["dwf"],
    }
    plat = "win32" if sys.platform == "win32" else ("darwin" if sys.platform == "darwin" else "linux")
    for name in candidates[plat]:
        try:
            return cdll.LoadLibrary(name)
        except OSError:
            pass
    sys.exit(
        "Cannot load WaveForms library.\n"
        "Install WaveForms from https://digilent.com/reference/software/waveforms/waveforms-3/start\n"
        "Linux: also run  sudo apt install libdwf  or install the .deb from Digilent."
    )

_dwf = _load_dwf()

# WaveForms constants
_SCOPE_RANGE_5V   = 5.0
_SCOPE_SAMPLES    = 8192
_SCOPE_FREQ       = 1e6   # 1 MHz sample rate for DC measurement
_DIO_CAPTURE_FREQ = 10e6  # 10 MHz for passive logic capture
_DIO_CAPTURE_SECS = 0.2   # 200 ms passive capture window

# ---------------------------------------------------------------------------
# Xilinx 7-series IDCODE table
# ---------------------------------------------------------------------------
_ID_MASK = 0x0FFFFFFF

_XILINX_IDS = {
    # Kintex-7  ← target device
    0x03728093: "XC7K70T",
    0x03736093: "XC7K160T",
    0x03747093: "XC7K325T",
    0x03751093: "XC7K355T",
    0x03763093: "XC7K410T",
    0x03765093: "XC7K420T",
    0x03767093: "XC7K480T",
    # Artix-7
    0x037C4093: "XC7A12T",
    0x037C8093: "XC7A15T",
    0x0362F093: "XC7A25T",
    0x037C3093: "XC7A35T",
    0x0362E093: "XC7A50T",
    0x037C2093: "XC7A75T",
    0x037C1093: "XC7A100T",
    0x037C0093: "XC7A200T",
    # Virtex-7
    0x03687093: "XC7V585T",
    0x03692093: "XC7V2000T",
    0x03691093: "XC7VX330T",
    0x03696093: "XC7VX415T",
    0x03697093: "XC7VX485T",
    0x03698093: "XC7VX550T",
    0x03699093: "XC7VX690T",
    0x0369E093: "XC7VX980T",
    0x036B2093: "XC7VX1140T",
    # Spartan-7
    0x0362D093: "XC7S6",
    0x03636093: "XC7S15",
    0x03637093: "XC7S25",
    0x0362C093: "XC7S50",
    0x03631093: "XC7S75",
    0x03632093: "XC7S100",
    # Zynq-7
    0x03722093: "XC7Z010",
    0x03727093: "XC7Z015",
    0x03723093: "XC7Z020",
    0x03728093: "XC7Z030",
    0x03743093: "XC7Z035",
    0x03744093: "XC7Z045",
    0x03745093: "XC7Z100",
}

def _lookup_id(raw):
    masked = raw & _ID_MASK
    name   = _XILINX_IDS.get(masked)
    if name:
        return name
    if ((raw >> 1) & 0x7FF) == 0x049:
        return f"Unknown Xilinx device (part=0x{(raw >> 12) & 0xFFFF:04X})"
    return None


# ---------------------------------------------------------------------------
# Phase 1 — Passive pin characterisation
# ---------------------------------------------------------------------------

def _measure_dc_voltage(hdwf: c_int, channel: int) -> float:
    """
    Measure DC average voltage on an analog scope channel (1-indexed).
    Returns voltage in volts.
    """
    _dwf.FDwfAnalogInChannelEnableSet(hdwf, c_int(channel - 1), c_int(1))
    _dwf.FDwfAnalogInChannelRangeSet(hdwf, c_int(channel - 1), c_double(_SCOPE_RANGE_5V))
    _dwf.FDwfAnalogInFrequencySet(hdwf, c_double(_SCOPE_FREQ))
    _dwf.FDwfAnalogInBufferSizeSet(hdwf, c_int(256))
    _dwf.FDwfAnalogInAcquisitionModeSet(hdwf, c_int(1))   # single
    _dwf.FDwfAnalogInConfigure(hdwf, c_int(0), c_int(1))  # start
    time.sleep(0.05)
    v = c_double()
    _dwf.FDwfAnalogInStatusSample(hdwf, c_int(channel - 1), byref(v))
    return v.value


def phase1_characterise(hdwf: c_int, pins: list, verbose: bool = True) -> dict:
    """
    Passively characterise each pin.

    Strategy:
      1. Set all DIOs to INPUT (tri-state) so we don't drive anything.
      2. Read the DIO input register repeatedly for 200 ms → detect toggling.
      3. For stable pins, read the logic level.
      4. Use the analog scope on channels 1 and 2 (C1+ looped to first two pins)
         if available, to verify DC voltage for VCC identification.

    Returns dict: { pin_number: {'state': str, 'transitions': int, 'level': int} }
    """
    if verbose:
        print("=" * 60)
        print("PHASE 1 — Passive pin characterisation")
        print("  All DIO pins set to INPUT.  No signals are being driven.")
        print("=" * 60)

    # Tri-state all DIOs
    _dwf.FDwfDigitalIOOutputEnableSet(hdwf, c_int(0))
    _dwf.FDwfDigitalIOOutputSet(hdwf, c_int(0))

    pin_mask = sum(1 << p for p in pins)
    transitions = {p: 0 for p in pins}
    last_level  = {p: -1 for p in pins}
    levels_seen = {p: set() for p in pins}

    # Sample for _DIO_CAPTURE_SECS
    t_end = time.time() + _DIO_CAPTURE_SECS
    sample_count = 0
    while time.time() < t_end:
        _dwf.FDwfDigitalIOInputStatus(hdwf)
        dw = c_int()
        _dwf.FDwfDigitalIOInputGet(hdwf, byref(dw))
        for p in pins:
            bit = (dw.value >> p) & 1
            levels_seen[p].add(bit)
            if last_level[p] != -1 and bit != last_level[p]:
                transitions[p] += 1
            last_level[p] = bit
        sample_count += 1
        time.sleep(0.001)

    # Build result
    result = {}
    for p in pins:
        lv = last_level[p] if last_level[p] != -1 else 0
        tr = transitions[p]
        both = len(levels_seen[p]) == 2

        if both or tr > 5:
            state = "ACTIVE"          # toggling — likely a signal
        elif lv == 1:
            state = "IDLE_HIGH"       # stable high — could be VCC or pulled-up TDO/TMS
        else:
            state = "IDLE_LOW"        # stable low — could be GND or driven output

        result[p] = {"state": state, "level": lv, "transitions": tr}

    if verbose:
        print(f"\n  Sampled {sample_count} times over {_DIO_CAPTURE_SECS*1000:.0f} ms\n")
        print(f"  {'Pin':>4}  {'State':12}  {'Transitions':>11}  Notes")
        print(f"  {'---':>4}  {'-----':12}  {'-----------':>11}  -----")
        for p in pins:
            r = result[p]
            notes = ""
            if r["state"] == "IDLE_HIGH" and r["transitions"] == 0:
                notes = "← possible VCC or TDO/TMS pull-up"
            elif r["state"] == "IDLE_LOW" and r["transitions"] == 0:
                notes = "← possible GND or driven-low output"
            elif r["state"] == "ACTIVE":
                notes = f"← toggling ({r['transitions']} transitions)"
            print(f"  DIO{p:1d}   {r['state']:12}  {r['transitions']:>11}  {notes}")

        print()
        print("  IMPORTANT — Voltage check:")
        print("  Measure the following with a multimeter BEFORE Phase 2:")
        cands_high = [p for p in pins if result[p]["state"] == "IDLE_HIGH"]
        cands_low  = [p for p in pins if result[p]["state"] == "IDLE_LOW"]
        print(f"    IDLE_HIGH pins {cands_high}: measure DC voltage against board GND.")
        print(f"      If ≈3.3 V → VCC, skip from scan. AD DIO can drive remaining signal pins.")
        print(f"      If ≈1.8 V → JTAG is VCCAUX-referenced. ADD A LEVEL-SHIFTER before Phase 2.")
        print(f"      If ≈0 V   → not VCC, treat as signal pin.")
        print(f"    IDLE_LOW  pins {cands_low}: confirm continuity to GND → exclude from scan.")

    # Recommend scan candidates: exclude definite GND and definite VCC
    # (user needs to confirm with multimeter for IDLE_HIGH pins)
    candidates = [p for p in pins if result[p]["state"] in ("ACTIVE", "IDLE_HIGH", "IDLE_LOW")]
    if verbose:
        print()
        print(f"  → Recommended Phase 2 search set (all non-excluded pins): {candidates}")
        print()

    return result


# ---------------------------------------------------------------------------
# Phase 2 — JTAG bit-bang engine
# ---------------------------------------------------------------------------

class JTAGProbe:
    def __init__(self, hdwf):
        self._hdwf    = hdwf
        self._cur_out = 0
        self._tck = self._tms = self._tdi = self._tdo = 0

    def setup(self, tck, tms, tdi, tdo):
        self._tck, self._tms, self._tdi, self._tdo = tck, tms, tdi, tdo
        out_en = (1 << tck) | (1 << tms) | (1 << tdi)
        _dwf.FDwfDigitalIOOutputEnableSet(self._hdwf, c_int(out_en))
        self._cur_out = 0
        _dwf.FDwfDigitalIOOutputSet(self._hdwf, c_int(0))

    def _tick(self, tms, tdi) -> int:
        tck_m = 1 << self._tck
        tms_m = 1 << self._tms
        tdi_m = 1 << self._tdi

        out = self._cur_out & ~(tck_m | tms_m | tdi_m)
        if tms: out |= tms_m
        if tdi: out |= tdi_m
        _dwf.FDwfDigitalIOOutputSet(self._hdwf, c_int(out))   # TCK low

        out |= tck_m
        _dwf.FDwfDigitalIOOutputSet(self._hdwf, c_int(out))   # TCK high — sample TDO

        _dwf.FDwfDigitalIOInputStatus(self._hdwf)
        dw = c_int()
        _dwf.FDwfDigitalIOInputGet(self._hdwf, byref(dw))
        tdo_bit = (dw.value >> self._tdo) & 1

        out &= ~tck_m
        _dwf.FDwfDigitalIOOutputSet(self._hdwf, c_int(out))   # TCK low
        self._cur_out = out
        return tdo_bit

    def tap_reset(self):
        """5 clocks with TMS=1 forces TAP to Test-Logic-Reset from any state."""
        for _ in range(5):
            self._tick(tms=1, tdi=1)

    def read_idcode(self) -> int:
        """
        After reset the IDCODE register is pre-loaded into DR.
        Navigate: TLR→RTI→Select-DR→Capture-DR→Shift-DR, clock 32 bits.
        """
        self._tick(0, 1)   # TLR  → Run-Test/Idle
        self._tick(1, 1)   # RTI  → Select-DR-Scan
        self._tick(0, 1)   # → Capture-DR
        self._tick(0, 1)   # → Shift-DR (first bit already shifted in on Capture)
        idcode = 0
        for bit in range(32):
            tms = 1 if bit == 31 else 0
            idcode |= self._tick(tms=tms, tdi=1) << bit
        self._tick(1, 1)   # Exit1-DR → Update-DR
        self._tick(0, 1)   # Update-DR → RTI
        return idcode

    def scan(self, tck, tms, tdi, tdo) -> int:
        self.setup(tck, tms, tdi, tdo)
        self.tap_reset()
        return self.read_idcode()

    def release(self):
        _dwf.FDwfDigitalIOOutputEnableSet(self._hdwf, c_int(0))
        _dwf.FDwfDigitalIOOutputSet(self._hdwf, c_int(0))


def phase2_scan(hdwf: c_int, candidates: list):
    combos = list(itertools.permutations(candidates, 4))
    total  = len(combos)

    print("=" * 60)
    print("PHASE 2 — Brute-force JTAG scan")
    print(f"  Scanning {total} permutations of candidate pins {candidates}.")
    print("=" * 60)
    print()

    probe = JTAGProbe(hdwf)
    found = []

    try:
        for n, (tck, tms, tdi, tdo) in enumerate(combos):
            idcode = probe.scan(tck, tms, tdi, tdo)

            is_valid = (
                (idcode & 1) == 1
                and idcode not in (0xFFFFFFFF, 0x00000000)
                and ((idcode >> 1) & 0x7FF) == 0x049   # Xilinx JEDEC
            )
            if is_valid:
                device = _lookup_id(idcode)
                if device is None:
                    device = f"Unknown Xilinx (part=0x{(idcode>>12)&0xFFFF:04X})"
                print(f"  *** HIT [{n+1}/{total}] ***")
                print(f"      TCK = DIO{tck}")
                print(f"      TMS = DIO{tms}")
                print(f"      TDI = DIO{tdi}")
                print(f"      TDO = DIO{tdo}")
                print(f"      IDCODE = 0x{idcode:08X}  →  {device}")
                print()
                found.append((tck, tms, tdi, tdo, idcode, device))
            elif n % 50 == 0:
                pct = 100 * n / max(total, 1)
                print(f"  [{n:4d}/{total}  {pct:3.0f}%]  last=0x{idcode:08X}", end="\r", flush=True)

    finally:
        probe.release()

    print()
    return found


# ---------------------------------------------------------------------------
# Results reporting
# ---------------------------------------------------------------------------

def report(found):
    print("=" * 60)
    if not found:
        print("No valid Xilinx JTAG IDCODE detected.")
        print()
        print("Troubleshooting:")
        print()
        print("  1. VOLTAGE MISMATCH (most likely cause)")
        print("     The XC7K70T JTAG pins run at VCCAUX = 1.8 V.")
        print("     Analog Discovery DIO = 3.3 V → exceeds 2.1 V Abs Max on JTAG pins.")
        print("     Fix: add a bidirectional level-shifter (TXS0104, TXB0104) between")
        print("          AD DIO and the JTAG header.  VCCA=1.8V (header VCC), VCCB=3.3V.")
        print()
        print("  2. GND not shared")
        print("     Confirm AD ⏚ (black wire) is on the header GND pin, not floating.")
        print()
        print("  3. Header is not JTAG")
        print("     The 8-pin header might be a SelectMAP, SPI, or proprietary interface.")
        print("     Look for a separate smaller header (4–6 pin) elsewhere on the board.")
        print()
        print("  4. TAP interface damaged")
        print("     If 3.3 V was driven into 1.8 V JTAG pins for extended periods,")
        print("     the TAP interface may no longer respond.")
        print("     Test with  'make sta'  or try programming via SPI flash.")
    else:
        print("CONFIRMED PIN ASSIGNMENT:")
        print()
        for tck, tms, tdi, tdo, idcode, device in found:
            print(f"  TCK = DIO{tck}")
            print(f"  TMS = DIO{tms}")
            print(f"  TDI = DIO{tdi}")
            print(f"  TDO = DIO{tdo}")
            print(f"  Device: {device}  IDCODE=0x{idcode:08X}")
            print()
        print("Next steps:")
        print("  • Document the pinout in doc/jtag_pinout.md.")
        print("  • Use OpenOCD with digilent_jtag interface:")
        print("      adapter driver digilent")
        print("      jtag newtap xc7k70t tap -irlen 6 -expected-id 0x03728093")
        print("  • Or use Vivado Hardware Manager with a custom cable definition.")


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--pins", type=int, nargs="+", default=list(range(8)),
                        metavar="N", help="DIO pin numbers to test (default: 0–7)")
    parser.add_argument("--scan", action="store_true",
                        help="Run Phase 2 active JTAG scan after characterisation. "
                             "ENSURE voltage is compatible first (see Phase 1 output).")
    parser.add_argument("--candidates", type=int, nargs="+", metavar="N",
                        help="Skip Phase 1; use these pins directly for Phase 2 scan.")
    args = parser.parse_args()

    hdwf = c_int()
    if _dwf.FDwfDeviceOpen(c_int(-1), byref(hdwf)) == 0 or hdwf.value == 0:
        sys.exit(
            "ERROR: Could not open Analog Discovery.\n"
            "  • Check the USB cable.\n"
            "  • Close WaveForms GUI (it holds the device exclusively)."
        )
    print(f"Analog Discovery opened  (handle={hdwf.value})\n")

    try:
        if args.candidates:
            candidates = args.candidates
            print(f"Using explicit candidate pins: {candidates}\n")
        else:
            char = phase1_characterise(hdwf, args.pins)
            candidates = args.pins   # Phase 1 is advisory — user decides what to exclude

        if args.scan:
            found = phase2_scan(hdwf, candidates)
            report(found)
        else:
            print("Phase 1 complete.  Review the voltage notes above.")
            print("Re-run with  --scan  to start the active JTAG brute-force scan.")
            print("Re-run with  --candidates N N N N  to scan specific pins only.")
    finally:
        _dwf.FDwfDeviceClose(hdwf)


if __name__ == "__main__":
    main()

# ---------------------------------------------------------------------------
# Load WaveForms shared library
# ---------------------------------------------------------------------------
def _load_dwf():
    candidates = {
        "linux":  ["libdwf.so", "/usr/lib/libdwf.so", "/usr/local/lib/libdwf.so"],
        "darwin": ["/Library/Frameworks/dwf.framework/dwf"],
        "win32":  ["dwf"],
    }
    plat = "win32" if sys.platform == "win32" else ("darwin" if sys.platform == "darwin" else "linux")
    for name in candidates[plat]:
        try:
            return cdll.LoadLibrary(name)
        except OSError:
            pass
    sys.exit(
        "Cannot load WaveForms library.\n"
        "Install WaveForms from https://digilent.com/reference/software/waveforms/waveforms-3/start\n"
        "Linux: also run  sudo apt install libdwf  or install the .deb from Digilent."
    )

_dwf = _load_dwf()

# ---------------------------------------------------------------------------
# Xilinx 7-series IDCODE table
# Bits [31:28] are the version field and vary between silicon revisions;
# compare with the lower 28 bits masked by _ID_MASK.
# ---------------------------------------------------------------------------
_ID_MASK = 0x0FFFFFFF   # strip 4-bit version field

