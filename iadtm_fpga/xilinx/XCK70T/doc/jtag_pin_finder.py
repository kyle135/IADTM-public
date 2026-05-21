#!/usr/bin/env python3
"""
jtag_pin_finder.py — JTAG pin discovery for HVS HYVISION PCIE-OPT01 (XC7K70T)
==============================================================================

Board connector (from xc7k70t_guide.docx, confirmed by physical inspection):
  Connector:  6-pin, 1.25 mm pitch, Molex PicoBlade compatible
  Location:   PCIe bracket (rear I/O panel)
  Signals:    VCC (3.3 V), GND, TCK, TMS, TDI, TDO  — manufacturer order UNKNOWN
  Voltage:    3.3 V.  Analog Discovery DIO (3.3 V) is directly compatible.
              No level-shifter required.
  Cable:      Adafruit 4926 (1.25 mm 6-pin PicoBlade, ~$1.25) recommended.
              WARNING: JST PH 2.0 mm does NOT fit — wrong pitch.

XC7K70T dedicated JTAG pin pull states (when nothing drives them):
  TCK  → 100 kΩ pull-DOWN to GND  → reads STABLE_LOW
  TMS  → 100 kΩ pull-UP to VCCIO  → reads STABLE_HIGH
  TDI  → 100 kΩ pull-UP to VCCIO  → reads STABLE_HIGH
  TDO  → high-impedance output    → may be STABLE_HIGH, STABLE_LOW, or ACTIVE
  VCC  → 3.3 V supply rail        → reads STABLE_HIGH  (stable, stiff)
  GND  → board ground plane       → reads STABLE_LOW   (cannot be overridden)

Phase 1 — Passive characterisation (safe — no signals driven)
  Samples all DIO pins for 200 ms in INPUT (tristate) mode.
  Classifies each pin as STABLE_HIGH, STABLE_LOW, or ACTIVE (toggling).
  Optional GND identification: briefly drives each STABLE_LOW pin HIGH for 2 ms.
    GND stays LOW (supply plane holds it down).  TCK goes HIGH (pull-down weak).

Phase 2 — Smart brute-force JTAG scan
  Uses Phase 1 results to build a reduced search space:
    STABLE_LOW  → TCK candidates  (typ. 2 pins: GND + TCK)
    STABLE_HIGH → VCC/TMS/TDI/TDO candidates  (typ. 3–4 pins)
    ACTIVE      → TDO candidates  (high-impedance FPGA output often appears active)
  Smart search:  2 LOW × P(4 HIGH, 3)  =  48 combinations  (vs 1680 blind)
  Exclude known power pins with --vcc N --gnd N to reduce to 6 combinations.

Hardware wiring — RECOMMENDED (all 6 header pins on DIO, external GND reference)
----------------------------------------------------------------------------------
  AD GND (⏚)  → PCIe bracket metal  ← USE THIS, not a JTAG header pin!
                 The bracket is solid board GND with zero ambiguity.
                 DO NOT connect AD GND to a JTAG header pin — you do not know
                 which one is GND yet, and connecting it to VCC will short 3.3 V
                 onto the PC's USB ground rail.

  DIO0–DIO5   → all 6 header pins, one-to-one in any order
                 Phase 1 will identify which DIO is GND (stays LOW when driven HIGH)
                 and which is TCK (goes HIGH when driven HIGH).

  DIO6, DIO7  → leave unconnected

  If you accidentally connected AD GND to a JTAG header pin instead of the bracket:
    1. Power off the board AND the PC immediately (risk of USB damage if VCC was used).
    2. Move the AD GND wire to the PCIe bracket metal.
    3. Move whichever JTAG pin was on AD GND back to DIO0–DIO5.
    4. Re-run this script from Phase 1.

Usage
-----
  python3 jtag_pin_finder.py                        # Phase 1 only (safe)
  python3 jtag_pin_finder.py --scan                 # Phase 1 + smart Phase 2
  python3 jtag_pin_finder.py --vcc 3 --scan         # exclude DIO3 as VCC
  python3 jtag_pin_finder.py --gnd 0 --scan         # mark DIO0 as GND, skip it
  python3 jtag_pin_finder.py --no-gnd-test --scan   # skip drive-high GND pulse
  python3 jtag_pin_finder.py --candidates 1 2 3 4 --scan   # explicit 4-pin scan
  python3 jtag_pin_finder.py --pins 0 1 2 3 4 5    # test DIO0-5 (default, 6-pin header)
"""

import argparse
import itertools
import sys
import threading
import time
from ctypes import byref, c_double, c_int, cdll
from typing import Any

# ---------------------------------------------------------------------------
# Load WaveForms shared library (with timeout — libdwf hangs if adept.runtime
# is absent, so we load in a daemon thread with a 5-second deadline)
# ---------------------------------------------------------------------------
_LOAD_TIMEOUT = 5.0   # seconds before declaring the library broken/absent

def _try_load_lib(name: str, out: dict) -> None:
    """Worker: attempt to load the shared library; store result in out."""
    try:
        out["lib"] = cdll.LoadLibrary(name)
    except OSError as exc:
        out["err"] = str(exc)

def _load_dwf():
    candidates = {
        "linux":  ["libdwf.so", "/lib/libdwf.so", "/lib64/libdwf.so",
                   "/usr/lib/libdwf.so", "/usr/lib64/libdwf.so",
                   "/usr/local/lib/libdwf.so"],
        "darwin": ["/Library/Frameworks/dwf.framework/dwf"],
        "win32":  ["dwf"],
    }
    plat = ("win32" if sys.platform == "win32"
            else "darwin" if sys.platform == "darwin"
            else "linux")
    for name in candidates[plat]:
        out: dict = {}
        t = threading.Thread(target=_try_load_lib, args=(name, out), daemon=True)
        t.start()
        t.join(timeout=_LOAD_TIMEOUT)
        if "lib" in out:
            return out["lib"]
        if t.is_alive():
            print(f"  [warning] {name}: load timed out after {_LOAD_TIMEOUT:.0f}s "
                  f"(digilent.adept.runtime missing?), skipping.", file=sys.stderr)
        # else: OSError — not found, try next candidate
    sys.exit(
        "Cannot load WaveForms library.\n"
        "Install WaveForms from https://digilent.com/reference/software/waveforms/waveforms-3/start\n"
        "RHEL/AlmaLinux: sudo rpm -i digilent.adept.runtime_*.x86_64.rpm  then\n"
        "                sudo rpm -i --nodeps digilent.waveforms_*.x86_64.rpm\n"
        "Ubuntu/Debian:  sudo apt install libdwf\n"
        "Tip: use ft232h_jtag_finder.py instead (pyftdi, no WaveForms needed)."
    )

_dwf: Any = None  # loaded lazily in main() to avoid hanging on import/compile

# Analog scope constants used by _measure_dc_voltage
_SCOPE_RANGE_5V = 5.0   # ±5 V full-scale range
_SCOPE_FREQ = 20_000.0  # 20 kHz sample rate (DC average)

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


_PHASE1_SAMPLE_SECS = 0.2   # 200 ms passive sample window


def _read_dio(hdwf: c_int) -> int:
    """Read current state of all DIO pins as a bitmask."""
    _dwf.FDwfDigitalIOInputStatus(hdwf)
    dw = c_int()
    _dwf.FDwfDigitalIOInputGet(hdwf, byref(dw))
    return dw.value


def phase1_characterise(hdwf: c_int, pins: list,
                        gnd_test: bool = True,
                        verbose: bool = True) -> dict:
    """
    Passively characterise each DIO pin and optionally identify GND.

    Strategy:
      1. Tristate all DIOs, sample 200 ms → detect toggling vs stable.
      2. For STABLE_LOW pins: briefly drive HIGH for 2 ms (one at a time).
         GND stays LOW (supply plane cannot be overridden by DIO output).
         TCK goes HIGH (100 kΩ pull-down is easily overridden).
         Skip with gnd_test=False if you prefer to use a multimeter instead.

    Returns dict: { pin: {'state': str, 'transitions': int, 'level': int,
                           'gnd_test': bool|None} }
      state = 'STABLE_HIGH' | 'STABLE_LOW' | 'ACTIVE'
      gnd_test: True  = responded to drive (signal pin, e.g. TCK)
                False = stayed LOW despite drive (GND/power pin)
                None  = test not run
    """
    if verbose:
        print("=" * 64)
        print("PHASE 1 — Passive pin characterisation")
        print("  All DIO pins set to INPUT (tristate).  No signals driven.")
        print("=" * 64)

    # --- tristate all DIOs ---
    _dwf.FDwfDigitalIOOutputEnableSet(hdwf, c_int(0x0000))
    _dwf.FDwfDigitalIOOutputSet(hdwf,       c_int(0x0000))

    transitions = {p: 0 for p in pins}
    last_level  = {p: -1 for p in pins}
    levels_seen = {p: set() for p in pins}

    t_end = time.time() + _PHASE1_SAMPLE_SECS
    n_samples = 0
    while time.time() < t_end:
        dw = _read_dio(hdwf)
        for p in pins:
            bit = (dw >> p) & 1
            levels_seen[p].add(bit)
            if last_level[p] not in (-1, bit):
                transitions[p] += 1
            last_level[p] = bit
        n_samples += 1
        time.sleep(0.001)

    # --- classify ---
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
        result[p] = {"state": state, "level": lv,
                     "transitions": tr, "gnd_test": None}

    if verbose:
        print(f"\n  Sampled {n_samples} times over "
              f"{_PHASE1_SAMPLE_SECS * 1000:.0f} ms\n")
        print(f"  {'DIO':>4}  {'State':13}  {'Trans':>5}  Notes")
        print(f"  {'---':>4}  {'-----':13}  {'-----':>5}  -----")
        for p in pins:
            r = result[p]
            if r["state"] == "STABLE_HIGH":
                notes = "\u2190 VCC (3.3 V) or TMS/TDI/TDO pull-up"
            elif r["state"] == "STABLE_LOW":
                notes = "\u2190 GND (board ground) or TCK (pull-down)"
            else:
                notes = f"\u2190 toggling ({r['transitions']} transitions) \u2014 TDO or unconnected"
            print(f"  DIO{p:<1}   {r['state']:13}  {r['transitions']:>5}  {notes}")

    # --- GND identification via brief drive-high pulse ---
    low_pins = [p for p in pins if result[p]["state"] == "STABLE_LOW"]
    if gnd_test and low_pins:
        if verbose:
            print(f"\n  GND test \u2014 brief 2 ms drive-HIGH on STABLE_LOW pins {low_pins}")
            print("    GND: stays LOW (supply plane holds it)")
            print("    TCK: goes HIGH (only a 100 k\u03a9 pull-down to overcome)")

        _dwf.FDwfDigitalIOOutputEnableSet(hdwf, c_int(0x0000))
        _dwf.FDwfDigitalIOOutputSet(hdwf,       c_int(0x0000))

        for p in low_pins:
            en_mask  = 1 << p
            out_mask = 1 << p
            _dwf.FDwfDigitalIOOutputEnableSet(hdwf, c_int(en_mask))
            _dwf.FDwfDigitalIOOutputSet(hdwf,       c_int(out_mask))
            time.sleep(0.002)

            dw = _read_dio(hdwf)
            responded = bool((dw >> p) & 1)

            _dwf.FDwfDigitalIOOutputEnableSet(hdwf, c_int(0x0000))
            _dwf.FDwfDigitalIOOutputSet(hdwf,       c_int(0x0000))
            time.sleep(0.002)

            result[p]["gnd_test"] = responded
            if verbose:
                label = ("TCK \u2014 pull-down responded (signal pin)"
                         if responded else "GND \u2014 stayed LOW (supply pin)")
                print(f"    DIO{p}: {label}")

    if verbose:
        print()
        _print_phase1_summary(pins, result)

    return result


def _print_phase1_summary(pins: list, result: dict):
    print("\u2500" * 64)
    print("  Phase 1 Summary")
    print("\u2500" * 64)

    high_pins   = [p for p in pins if result[p]["state"] == "STABLE_HIGH"]
    low_pins    = [p for p in pins if result[p]["state"] == "STABLE_LOW"]
    active_pins = [p for p in pins if result[p]["state"] == "ACTIVE"]
    gnd_pins    = [p for p in low_pins if result[p]["gnd_test"] is False]
    tck_pins    = [p for p in low_pins if result[p]["gnd_test"] is True]

    print(f"\n  STABLE_HIGH {high_pins}")
    print( "    \u2192 one is VCC (3.3 V), rest are TMS/TDI (pull-ups).")
    print( "    \u2192 To find VCC: measure with multimeter (board powered OFF).")
    print( "       Then re-run:  python3 jtag_pin_finder.py --vcc N --scan")
    if gnd_pins:
        print(f"\n  GND (confirmed): DIO{gnd_pins[0]}")
    if tck_pins:
        print(f"  TCK (confirmed): DIO{tck_pins[0]}")
    if active_pins:
        print(f"\n  ACTIVE {active_pins}")
        print( "    \u2192 likely TDO (high-impedance FPGA output) or unconnected wire.")
    print()
    # Estimate combos
    n_low  = max(len([p for p in low_pins if result[p].get("gnd_test") is not False]), 1)
    n_high = len(high_pins) + len(active_pins)
    import math
    n_combos = n_low * (math.perm(n_high, 3) if n_high >= 3 else 1)
    print(f"  Estimated Phase 2 search space: ~{n_combos} combinations")
    print( "  (Scan completes in seconds.)")
    print()
    print("  Next step:")
    print("    python3 jtag_pin_finder.py --scan               # run scan now")
    print("    python3 jtag_pin_finder.py --vcc N --gnd N --scan  # after multimeter")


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


def _build_search_space(phase1: dict | None,
                        all_pins: list,
                        vcc_pin: int | None,
                        gnd_pin: int | None,
                        explicit_candidates: list | None) -> list:
    """
    Build the list of (TCK, TMS, TDI, TDO) tuples to try in Phase 2.

    Priority:
      1. explicit_candidates → P(candidates, 4) permutations.
      2. phase1 results → smart grouping.
      3. Fallback → P(all_pins minus power pins, 4).
    """
    if explicit_candidates is not None:
        return list(itertools.permutations(explicit_candidates, 4))

    # Build exclusion set (known power pins)
    excl = set()
    if vcc_pin is not None:
        excl.add(vcc_pin)
    if gnd_pin is not None:
        excl.add(gnd_pin)
    if phase1:
        # Also exclude any pin that failed the drive-high GND test (stayed LOW)
        excl.update(p for p in all_pins
                    if phase1.get(p, {}).get("gnd_test") is False)

    if phase1 is None:
        cands = [p for p in all_pins if p not in excl]
        return list(itertools.permutations(cands, 4))

    low_pins    = [p for p in all_pins
                   if p not in excl and phase1.get(p, {}).get("state") == "STABLE_LOW"]
    high_pins   = [p for p in all_pins
                   if p not in excl and phase1.get(p, {}).get("state") == "STABLE_HIGH"]
    active_pins = [p for p in all_pins
                   if p not in excl and phase1.get(p, {}).get("state") == "ACTIVE"]

    combos = []

    if low_pins and high_pins:
        # TDO is most likely ACTIVE (floating FPGA output); fall back to HIGH
        tdo_pool = active_pins if active_pins else high_pins

        # Primary: TCK from LOW, TDO from ACTIVE/HIGH, TMS+TDI from remaining HIGH
        for tck in low_pins:
            for tdo in tdo_pool:
                remaining = [p for p in high_pins if p != tdo]
                for tms, tdi in itertools.permutations(remaining, 2):
                    combos.append((tck, tms, tdi, tdo))

        # Secondary: TDO from HIGH pool (in case TDO shows stable high)
        if tdo_pool is not high_pins:
            for tck in low_pins:
                for tdo in high_pins:
                    remaining = [p for p in high_pins if p != tdo]
                    for tms, tdi in itertools.permutations(remaining, 2):
                        c = (tck, tms, tdi, tdo)
                        if c not in combos:
                            combos.append(c)
    else:
        # No useful grouping — try all permutations of non-power pins
        cands = [p for p in all_pins if p not in excl]
        combos = list(itertools.permutations(cands, 4))

    return combos


def phase2_scan(hdwf: c_int, combos: list) -> list:
    """
    Iterate (TCK, TMS, TDI, TDO) combinations, looking for a Xilinx IDCODE.
    Returns list of (tck, tms, tdi, tdo, idcode, device_name) for each hit.
    """
    total = len(combos)
    print("=" * 64)
    print("PHASE 2 — Smart JTAG scan")
    print(f"  Trying {total} (TCK, TMS, TDI, TDO) combinations.")
    print("=" * 64)
    print()

    probe = JTAGProbe(hdwf)
    found = []

    try:
        for n, (tck, tms, tdi, tdo) in enumerate(combos):
            idcode = probe.scan(tck, tms, tdi, tdo)

            is_valid = (
                (idcode & 1) == 1
                and idcode not in (0xFFFFFFFF, 0x00000000)
                and ((idcode >> 1) & 0x7FF) == 0x049   # Xilinx JEDEC code
            )
            if is_valid:
                device = _lookup_id(idcode) or \
                         f"Unknown Xilinx (part=0x{(idcode >> 12) & 0xFFFF:04X})"
                print(f"  *** HIT [{n + 1}/{total}] ***")
                print(f"      TCK = DIO{tck}")
                print(f"      TMS = DIO{tms}")
                print(f"      TDI = DIO{tdi}")
                print(f"      TDO = DIO{tdo}")
                print(f"      IDCODE = 0x{idcode:08X}  \u2192  {device}")
                print()
                found.append((tck, tms, tdi, tdo, idcode, device))
            elif n % 10 == 0:
                pct = 100 * n / max(total, 1)
                print(
                    f"  [{n:4d}/{total}  {pct:3.0f}%]  "
                    f"TCK=DIO{tck} TMS=DIO{tms} TDI=DIO{tdi} TDO=DIO{tdo}  "
                    f"IDCODE=0x{idcode:08X}",
                    end="\r", flush=True
                )
    finally:
        probe.release()

    print()
    return found


# ---------------------------------------------------------------------------
# Results reporting
# ---------------------------------------------------------------------------

def report(found: list, vcc_pin: int | None = None, gnd_pins: list | None = None):
    print("=" * 64)
    if not found:
        print("RESULT: No valid Xilinx JTAG IDCODE detected.\n")
        print("Troubleshooting guide:\n")
        print("  1. IDENTIFY THE VCC AND GND PINS FIRST")
        print("     The connector has 6 pins: VCC, GND, TCK, TMS, TDI, TDO.")
        print("     Use a multimeter:")
        print("       Board OFF + continuity to PCIe bracket  \u2192 GND pin(s)")
        print("       Board ON  + DC voltage measurement      \u2192 ~3.3 V = VCC pin")
        print("     Then re-run:  python3 jtag_pin_finder.py --vcc N --gnd N --scan\n")
        print("  2. CONNECTOR NOT FULLY SEATED")
        print("     The 1.25 mm PicoBlade connector must click firmly into place.")
        print("     Easy to mis-seat by one pin.  Re-seat and try again.\n")
        print("  3. GND NOT SHARED BETWEEN AD AND BOARD")
        print("     AD \u23da (black wire) must be on the BOARD GND, not floating.")
        print("     Clip to the PCIe bracket metal (guaranteed ground).\n")
        print("  4. WRONG CONNECTOR OR ALTERNATE INTERFACE")
        print("     If no response at all, the connector might be SelectMAP or SPI.")
        print("     Try programming via SPI flash (see xc7k70t_guide.docx \u00a72.6).\n")
        print("  5. TAP INTERFACE DAMAGED")
        print("     If 3.3 V was previously driven into VCCAUX-referenced pins,")
        print("     the TAP may no longer respond.  Test via Vivado JTAG Hardware")
        print("     Manager with a known-good Platform Cable USB II as confirmation.")
    else:
        print("CONFIRMED PIN ASSIGNMENT:\n")
        for tck, tms, tdi, tdo, idcode, device in found:
            print(f"  TCK  = DIO{tck}")
            print(f"  TMS  = DIO{tms}")
            print(f"  TDI  = DIO{tdi}")
            print(f"  TDO  = DIO{tdo}")
            if vcc_pin is not None:
                print(f"  VCC  = DIO{vcc_pin}  (3.3 V reference)")
            if gnd_pins:
                print(f"  GND  = DIO{gnd_pins[0]}  (board ground)")
            print(f"\n  Device:  {device}")
            print(f"  IDCODE:  0x{idcode:08X}\n")

        print("Next steps:\n")
        print("  1. Record the pinout in  doc/jtag_pinout.md.\n")
        print("  2. Build the physical adapter (xc7k70t_guide.docx \u00a72.5):")
        print("     Cable: Adafruit 4926 (1.25 mm 6-pin PicoBlade, ~$1.25)")
        print("     Adapter target: Xilinx Platform Cable USB II (DLC10) or clone.\n")
        print("  3. Connect via Vivado \u2192 Hardware Manager \u2192 Open Target \u2192 Auto Connect.\n")
        print("  4. Or use OpenOCD with the Digilent JTAG driver:")
        print("       adapter driver digilent")
        print("       jtag newtap xc7k70t tap -irlen 6 -expected-id 0x03728093")
    print("=" * 64)


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    global _dwf
    # Load libdwf here (not at module level) so import/compile never hangs
    _dwf = _load_dwf()

    parser = argparse.ArgumentParser(
        description="JTAG pin finder for HVS HYVISION PCIE-OPT01 (XC7K70T).",
        formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--pins", type=int, nargs="+", default=list(range(6)), metavar="N",
        help="DIO pins to test (default: 0-5 for the 6-pin JTAG header)")
    parser.add_argument(
        "--scan", action="store_true",
        help="Run Phase 2 active JTAG scan after Phase 1 characterisation")
    parser.add_argument(
        "--no-gnd-test", dest="gnd_test", action="store_false", default=True,
        help="Skip the 2 ms drive-HIGH GND identification pulse in Phase 1")
    parser.add_argument(
        "--vcc", type=int, default=None, metavar="N",
        help="DIO number of the VCC pin (excluded from active scan)")
    parser.add_argument(
        "--gnd", type=int, default=None, metavar="N",
        help="DIO number of the GND pin (excluded from active scan)")
    parser.add_argument(
        "--candidates", type=int, nargs="+", metavar="N",
        help="Skip Phase 1; try all 4-pin permutations of exactly these pins")
    args = parser.parse_args()

    hdwf = c_int()
    if _dwf.FDwfDeviceOpen(c_int(-1), byref(hdwf)) == 0 or hdwf.value == 0:
        sys.exit(
            "ERROR: Could not open Analog Discovery.\n"
            "  \u2022 Check the USB cable and that the device has power.\n"
            "  \u2022 Close the WaveForms GUI (it holds exclusive device access)."
        )
    print(f"Analog Discovery opened  (handle = {hdwf.value})\n")

    # Sanity check: the 6-pin JTAG header should have ALL 6 pins on DIO.
    # If fewer than 6 are specified, one pin is probably on AD GND instead —
    # meaning AD GND may be connected to a non-GND JTAG pin (dangerous if VCC).
    if not args.candidates and len(args.pins) < 6:
        print("WARNING: Only %d DIO pin(s) specified for a 6-pin header." % len(args.pins))
        print("  The recommended wiring is:")
        print("    AD GND (\u23da)  \u2192 PCIe bracket metal (unambiguous board GND)")
        print("    DIO0\u2013DIO5  \u2192 all 6 JTAG header pins")
        print("  If AD GND is connected to one of the JTAG header pins instead,")
        print("  there is a risk that it is on the VCC pin (3.3 V \u2192 USB GND short).")
        print("  Power off the board and check before proceeding.")
        print()
        resp = input("  Continue anyway? [y/N] ").strip().lower()
        if resp != "y":
            _dwf.FDwfDeviceClose(hdwf)
            sys.exit("Aborted.")
        print()

    try:
        if args.candidates:
            print(f"Using explicit candidate pins: {args.candidates}\n")
            phase1_result = None
        else:
            phase1_result = phase1_characterise(
                hdwf, args.pins, gnd_test=args.gnd_test
            )

        if args.scan:
            combos = _build_search_space(
                phase1=phase1_result,
                all_pins=args.pins,
                vcc_pin=args.vcc,
                gnd_pin=args.gnd,
                explicit_candidates=args.candidates,
            )
            found = phase2_scan(hdwf, combos)

            confirmed_gnd = []
            if args.gnd is not None:
                confirmed_gnd.append(args.gnd)
            if phase1_result:
                confirmed_gnd += [
                    p for p in args.pins
                    if phase1_result.get(p, {}).get("gnd_test") is False
                ]

            report(found, vcc_pin=args.vcc, gnd_pins=confirmed_gnd)
        else:
            print("Phase 1 complete.  Review the summary above, then:")
            print("  python3 jtag_pin_finder.py --scan")
            print("  python3 jtag_pin_finder.py --vcc N --gnd N --scan")
    finally:
        _dwf.FDwfDeviceClose(hdwf)


if __name__ == "__main__":
    main()

