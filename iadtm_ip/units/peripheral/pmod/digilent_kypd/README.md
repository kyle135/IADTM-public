# digilent_kypd: Hex Keypad Reader with a PmodKYPD (Basys 2, ZedBoard)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that reads
a Digilent **PmodKYPD**, a 16-key hexadecimal keypad. Each key you press is
typed into the 7-segment display from the right, like a calculator.

The keys form a 4 × 4 matrix: each key connects one column wire to one row
wire. The FPGA pulls one column low at a time and reads which rows follow it
low.

## Files

| File | Purpose |
|---|---|
| `hdl/kypd_demo.v` | Top module: column scanner, debounce, key decode, typed entry, LEDs, 7-segment |
| `hdl/kypd_zedboard.sv` | ZedBoard wrapper: `kypd_demo` at 100 MHz, LEDs only |
| `syn/kypd_zedboard.xdc` | ZedBoard pins: the module plugged straight into JA (pull-ups), BTNC, LEDs |
| `syn/kypd_demo_basys2.ucf` | Basys 2 pin constraints: clock, BTN0, keypad on JA and JB with pull-ups, LEDs, 7-segment |
| `inc/digilent_kypd_filelist.mk`, `Makefile` | Repository build entry point: `make xilinx_ise_synth` (Basys 2), `make xilinx_bit` / `xilinx_program` (ZedBoard) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- Digilent **PmodKYPD**
- **Six female-to-female jumper wires** for the bottom row (or Digilent's
  2×6-pin to dual 6-pin Pmod splitter cable)

## Keypad layout

```
   ┌───┬───┬───┬───┐
   │ 1 │ 2 │ 3 │ A │   ROW1
   ├───┼───┼───┼───┤
   │ 4 │ 5 │ 6 │ B │   ROW2
   ├───┼───┼───┼───┤
   │ 7 │ 8 │ 9 │ C │   ROW3
   ├───┼───┼───┼───┤
   │ 0 │ F │ E │ D │   ROW4
   └───┴───┴───┴───┘
    COL1 COL2 COL3 COL4
```

## Wiring

The PmodKYPD has a **12-pin (2 × 6) connector**, and every Basys 2 Pmod header
is a single row of 6. This design uses the same arrangement as the
[Pmod OLEDrgb](../digilent_oledrgb/README.md), so the same jumper wires work
for either module:

- **Top row** (module pins 1–6, the columns) → **JA**. Plug it straight in,
  with pin 1 on JA1.
- **Bottom row** (module pins 7–12, the rows) → **JB**, with jumper wires:
  pin 7 to JB1, pin 8 to JB2, pin 9 to JB3, pin 10 to JB4, pin 11 to JB5
  (GND), and pin 12 to JB6 (3.3 V).

```
             PmodKYPD J1                        Basys 2
   ┌──────────────────────────────┐
   │  1 COL4   ◄──────────────────┼──────────── JA1  (B2)  kp_col[3]   (A B C D)
   │  2 COL3   ◄──────────────────┼──────────── JA2  (A3)  kp_col[2]   (3 6 9 E)
   │  3 COL2   ◄──────────────────┼──────────── JA3  (J3)  kp_col[1]   (2 5 8 F)
   │  4 COL1   ◄──────────────────┼──────────── JA4  (B5)  kp_col[0]   (1 4 7 0)
   │  5 GND    ───────────────────┼──────────── JA5  GND
   │  6 VCC    ◄──────────────────┼──────────── JA6  3.3 V
   │                              │
   │  7 ROW4   ───────────────────┼───────────► JB1  (C6)  kp_row[3]   (0 F E D)
   │  8 ROW3   ───────────────────┼───────────► JB2  (B6)  kp_row[2]   (7 8 9 C)
   │  9 ROW2   ───────────────────┼───────────► JB3  (C5)  kp_row[1]   (4 5 6 B)
   │ 10 ROW1   ───────────────────┼───────────► JB4  (B7)  kp_row[0]   (1 2 3 A)
   │ 11 GND    ───────────────────┼──────────── JB5  GND
   │ 12 VCC    ◄──────────────────┼──────────── JB6  3.3 V
   └──────────────────────────────┘

   Top row plugs straight into JA; bottom row to JB with jumper wires.
```

### Connection table

| Module pin | Signal | Keys | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|---|
| 1 | COL4 | A B C D | JA1 | **B2** | `kp_col[3]` |
| 2 | COL3 | 3 6 9 E | JA2 | **A3** | `kp_col[2]` |
| 3 | COL2 | 2 5 8 F | JA3 | **J3** | `kp_col[1]` |
| 4 | COL1 | 1 4 7 0 | JA4 | **B5** | `kp_col[0]` |
| 5 | GND | | JA5 | — | — |
| 6 | VCC | | JA6 (3.3 V) | — | — |
| 7 | ROW4 | 0 F E D | JB1 | **C6** | `kp_row[3]` |
| 8 | ROW3 | 7 8 9 C | JB2 | **B6** | `kp_row[2]` |
| 9 | ROW2 | 4 5 6 B | JB3 | **C5** | `kp_row[1]` |
| 10 | ROW1 | 1 2 3 A | JB4 | **B7** | `kp_row[0]` |
| 11 | GND | | JB5 | — | — |
| 12 | VCC | | JB6 (3.3 V) | — | — |

> **Sharing headers:** JA and JB are also used by
> the DA3 function generator and the OLEDrgb demo. The
> [Pmod DA4](../digilent_da4_wavegen/README.md) on JC can stay plugged in.

## Notes on safety

- Everything is 3.3 V logic.
- Wire the bottom row with the Basys 2 unplugged.
- The design only ever drives one column, and only low. The other three are
  released (high-impedance) and held high by the FPGA's pull-ups. This means
  pressing several keys at once cannot short a high output to a low one
  through the keypad. Digilent's own driver drives every column high or low,
  so it doesn't have this protection.

## Building and running

1. **From the repository:** `make xilinx_ise_synth` in this directory
   synthesizes the design for the XC3S100E-4CP132.
2. **Full flow in ISE:** create a project for your Basys 2's FPGA (XC3S100E
   or XC3S250E, CP132 package), then add `hdl/kypd_demo.v` and
   `syn/kypd_demo_basys2.ucf`. In *Generate Programming File → Properties →
   Startup Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Program** the `.bit` file with Digilent Adept, or with
   `djtgcfg prog -d Basys2 -i 0 -f kypd_demo.bit`.

## Using it

The display starts as `----`. Press **1**, **2**, **3**, **A**, and it shows
`123A`. Each new key pushes the others one place left. Press **BTN0** to clear
it.

| Indicator | Meaning |
|---|---|
| 7-segment | The last four keys typed. `-` marks places not yet typed. |
| Rightmost decimal point | Lit while any key is held |
| LD3–LD0 | Value of the last key typed, in binary |
| LD6 | More than one key held. That press is ignored. |
| LD7 | Any key held |

A key is typed only when it's pressed on its own, starting from no keys held.
If you hold one key and press a second, then let go of the first, the second
key isn't typed.

## How the design works

- **Scanning:** every 1 ms the design moves to the next column. It drives that
  column low, releases the others, and reads all four rows at the end of the
  1 ms (through a two-flip-flop synchronizer). A row that reads low has a
  pressed key in the active column. Four columns make a full 4 ms scan of all
  16 keys.
- **Debounce:** a new 16-key state is accepted only after five identical scans
  in a row (20 ms). Contact bounce lasts a few milliseconds, so it never makes
  it through.
- **Decode:** the accepted state is counted. With exactly one key held, its
  matrix position is turned into the printed label, using the table in the
  layout above.
- **Ghost keys:** pressing three keys on the corners of a rectangle (for
  example 1, 2 and 5) makes the fourth corner (4) read as pressed too. This
  is a property of any keypad matrix without diodes. Those presses show as
  multiple keys (LD6) and are ignored.

## ZedBoard

The PmodKYPD plugs straight into **JA**: the ZedBoard's headers are 12-pin, so
no jumper wires are needed. `hdl/kypd_zedboard.sv` runs `kypd_demo` unchanged
at 100 MHz (`COL_CLKS = 50_000`: 0.5 ms per column, 2 ms per scan, 10 ms
debounce). The ZedBoard has no 7-segment display, so the LEDs are the output.

| JA pin | FPGA pin | Signal | Keys |
|---|---|---|---|
| JA1 | Y11 | COL4 | A B C D |
| JA2 | AA11 | COL3 | 3 6 9 E |
| JA3 | Y10 | COL2 | 2 5 8 F |
| JA4 | AA9 | COL1 | 1 4 7 0 |
| JA7 | AB11 | ROW4 | 0 F E D |
| JA8 | AB10 | ROW3 | 7 8 9 C |
| JA9 | AB9 | ROW2 | 4 5 6 B |
| JA10 | AA8 | ROW1 | 1 2 3 A |

All eight lines have the FPGA's pull-ups on.

| Indicator / control | Meaning |
|---|---|
| LD3-LD0 | Value of the last key typed, in binary |
| LD6 | More than one key held. That press is ignored. |
| LD7 | Any key held |
| BTNC | Clear |

```
make xilinx_bit        # Vivado: synthesis, place and route, bitstream (timing must be met)
make xilinx_program    # load it over the J17 USB-JTAG port
```

**Hardware Verified on the ZedBoard** (2026-12-04, Vivado 2024.2, setup slack
4.7 ns at 100 MHz):
- 0, 2, 3, 5 and 6 typed the right values; 7 was seen (LD7).
- 1 and 4 registered only when pressed hard. Their row and column wires carry
  other keys correctly, so it's those two key switches on this keypad, not the
  design.
- 8 to F were not tried.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Nothing happens, display stays `----`, LD7 never lights | Bottom row not wired. The rows never reach the FPGA. Check JB1–JB4. |
| Every key in one column does nothing | That column's wire on JA. Check the module is seated with pin 1 on JA1. |
| Every key in one row does nothing | That row's jumper wire on JB |
| Keys typed as the wrong label | Rows or columns wired in a different order. Compare with the connection table. |
| LD6 lights with only one key held | A row wire touching another row, or a column touching another column |

## Notes

- The pin numbers in `syn/kypd_demo_basys2.ucf` match the repository's Basys 2
  constraints,
  [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
  Every pin is set to LVCMOS33, and the keypad pins have PULLUP.
- The pinout (columns on the top row, rows on the bottom row) and the key
  layout come from Digilent's PmodKYPD IP and driver in
  [vivado-library](https://github.com/Digilent/vivado-library)
  (`PmodKYPD.v`, `PmodKYPD.c`, and the key table `0FED789C456B123A` in the
  driver's example).
- On 2026-11-14 the full ISE flow (XST through BitGen, with the UCF) placed and
  routed the design in 180 of 960 slices, with a worst path of 12.1 ns against
  the 20 ns clock constraint.
- A scratch Verilator simulation with a 4 × 4 switch-matrix model checked:
  - one column low at a time;
  - typing, and all 16 labels;
  - the debounce, with a short press and a bouncy press;
  - two keys at once, and rollover;
  - the BTN0 clear.

  The bench is not checked in.
- Not tested on hardware on the Basys 2. Hardware Verified on the ZedBoard
  (2026-12-04; see [ZedBoard](#zedboard)).

## Simulation

`hvl/kypd_demo_tb.sv` (`make verilator_all`, passes in Verilator 5.48) checks all 16 keys with their printed labels on LED[3:0] and the 7-segment (last four keys, decimal point while held), LED[7] while a key is held, two keys at once (LED[6], nothing typed), a press shorter than the debounce, BTN0 clearing the entry and a held key typing once.
