# sipeed_btn4: ZedBoard Key Test with a Sipeed Tang PMOD-BTN

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Avnet/Digilent **ZedBoard** (Zynq-7000) that reads a Sipeed
Tang **PMOD-BTN**, a four-key button module, and shows which line each key drives
on a Sipeed **PMOD-DTx2** two-digit display ([`sipeed_dtx2`](../sipeed_dtx2/README.md)).

The design assumes nothing about how the keys are wired, so it doubles as a way to
map the module's pins.

## Files

| File | Purpose |
|---|---|
| `hdl/btn4_zedboard.sv` | Top: JB line scan, key detection, display, LEDs |
| `../sipeed_dtx2/hdl/dtx2_mux.sv` | DTx2 digit multiplexer (shared with `sipeed_dtx2`) |
| `syn/btn4_zedboard.xdc` | ZedBoard pins: PMOD-BTN on JB (pull-ups), PMOD-DTx2 on JA, LEDs, buttons |
| `inc/sipeed_btn4_filelist.mk`, `Makefile` | Repository build entry point |
| `README.md` | This file |

## Hardware

- Avnet/Digilent ZedBoard, JTAG over micro-USB J17
- Sipeed Tang **PMOD-BTN** in **JB**
- Sipeed **PMOD-DTx2** in **JA** (pin order as found in
  [`sipeed_dtx2`](../sipeed_dtx2/README.md#zedboard))

## Building and running

```
make xilinx_bit       # Vivado: synthesis, place and route, timing gate, bitstream
make xilinx_program   # load .xilinx_impl/btn4_zedboard/btn4_zedboard.bit over JTAG
```

Press and release **BTNC** without touching the key module: that is when the
design records each line's resting level.

## Reading the display

| Display | Meaning |
|---|---|
| `--` | Nothing pressed |
| `b` and a digit | A single-line key: its line's level differs from rest. The digit is the JB pin (1-4, 7-9, `A` = pin 10). |
| Two digits | A matrix key: it joins those two JB pins (lower on the left) |

LD7-LD0 light for each JB line taking part (LD0 = JB1 ... LD3 = JB4, LD4 = JB7 ...
LD7 = JB10), so two keys at once light more LEDs. BTNL / BTNR held: left / right
digit only.

## How the design works

Every 360 µs the design scans JB's eight signal lines, all pulled up in the XDC:

1. **Idle step:** no line driven; the levels are taken. A line whose idle level
   differs from its level just after reset is a pressed single-line key, whether
   the key pulls it to GND or to 3.3 V.
2. **Drive steps:** each line in turn is pulled low for 40 µs. Any other line
   that is high at idle and follows it low is joined to it by a matrix key.

A result must repeat for 16 scans (about 6 ms) before it shows, which debounces
the keys.

## Synthesis

Vivado 2024.2 for `xc7z020clg484-1` (`make xilinx_bit`, 2026-12-04): timing met
at 100 MHz (setup slack 3.9 ns, hold 0.19 ns).

## Verification

`hvl/btn4_zedboard_tb.sv` (`make verilator_all`, passes in Verilator 5.48) scans a modelled key matrix: idle with a line grounded from reset, a matrix key, a single-line key, two keys at once (the lowest pair is shown), a press shorter than `STABLE_SCANS`, the BTNL/BTNR holds and BTNC.

**Hardware Verified (🔌), 2026-12-04** on the ZedBoard (XC7Z020-1CLG484C), module
in JB: each of the four keys shows as a single-line key, on **JB10, JB9, JB2 and
JB1** (one key per line, in the order the keys were pressed), and `--` with no key
pressed.

| Key (as pressed) | 1st | 2nd | 3rd | 4th |
|---|---|---|---|---|
| JB pin | 10 | 9 | 2 | 1 |

Which key is which on the module's silkscreen, and whether a key pulls its line to
GND or to 3.3 V, were not recorded. With the pins known, a later version can read
the four lines directly instead of scanning.
