# sipeed_led8: Basys 2 LED Patterns on a Sipeed PMOD_LEDx8

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

The [iCESugar_led8](../iCESugar_led8/README.md) design, with pin constraints for
a Sipeed **PMOD_LEDx8**. This unit has no RTL of its own: its file list uses
`../iCESugar_led8/hdl/led8_demo.v`. The controls and patterns are described in
that unit's README:

| BTN0 mode | Display | LEDs |
|---|---|---|
| Chaser (starts here) | `ChAS` | One LED sweeps L1 → L8 and back |
| Counter | `Cnt` | 8-bit binary count, L1 the lowest bit |
| Switches | `HAnd` | L(*k*+1) follows SW*k* |
| All on | `ALL` | Every LED on |

The Basys 2's LD0–LD7 mirror L1–L8.

## Pictures

| Front | Back (pin labels) |
| --- | --- |
| ![Sipeed PMOD_LEDx8, front](doc/media/sipeed_pmod_ledx8_front.jpg) | ![Sipeed PMOD_LEDx8, back, with the pin labels](doc/media/sipeed_pmod_ledx8_back.jpg) |

Photos: Sipeed wiki, MIT License. See [`doc/media/SOURCES.md`](doc/media/SOURCES.md).

## Files

| File | Purpose |
|---|---|
| `doc/media/` | Photos of the module, front and back (Sipeed wiki, MIT License; see `SOURCES.md`) |
| `syn/led8_demo_sipeed_basys2.ucf` | Basys 2 pin constraints for the Sipeed module on JA and JB |
| `inc/sipeed_led8_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`). The file list points at `../iCESugar_led8/hdl`. |
| `NO_HDL.md` | Says where the RTL lives |
| `README.md` | This file |

## The module

Sipeed's wiki documents the module as "PMOD_LEDx8": eight LEDs, one per I/O
pin. If yours has a different number of LEDs, it's a different module, and
this pin file won't match it.

- **Polarity:** Sipeed's examples drive the pins inverted (`~pattern`), so an
  LED lights when its pin is **low**, the same as the iCESugar module.
- **Labels:** the back of the board names every pin. With the header at the
  top, the two rows read:

```
   L7   L5   L3   L1   GND  3V3
   L8   L6   L4   L2   GND  3V3
```

These labels also match the pins Sipeed's Tang Primer 25K examples use for this
module, and for their TF-card module on the same connector.

## Wiring

Wire by the labels on the back of the module:

- **Row "L7 L5 L3 L1 GND 3V3"** → **JA**. Plug it straight in, with L7 on JA1,
  GND on JA5, and 3V3 on JA6.
- **Row "L8 L6 L4 L2 GND 3V3"** → **JB**, through jumper wires.

```
         Sipeed PMOD_LEDx8                    Basys 2
   ┌────────────────────────────┐
   │  L7     ◄──────────────────┼──────────── JA1  (B2)  pmod_led[6]
   │  L5     ◄──────────────────┼──────────── JA2  (A3)  pmod_led[4]
   │  L3     ◄──────────────────┼──────────── JA3  (J3)  pmod_led[2]
   │  L1     ◄──────────────────┼──────────── JA4  (B5)  pmod_led[0]
   │  GND    ───────────────────┼──────────── JA5  GND
   │  3V3    ◄──────────────────┼──────────── JA6  3.3 V
   │                            │
   │  L8     ◄──────────────────┼──────────── JB1  (C6)  pmod_led[7]
   │  L6     ◄──────────────────┼──────────── JB2  (B6)  pmod_led[5]
   │  L4     ◄──────────────────┼──────────── JB3  (C5)  pmod_led[3]
   │  L2     ◄──────────────────┼──────────── JB4  (B7)  pmod_led[1]
   │  GND    ───────────────────┼──────────── JB5  GND
   │  3V3    ◄──────────────────┼──────────── JB6  3.3 V
   └────────────────────────────┘

   Labels as printed on the back. Row L7..L1 plugs straight into JA;
   row L8..L2 to JB with jumper wires. An LED lights when its pin is low.
```

### Connection table

| Module label | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|
| L7 | JA1 | **B2** | `pmod_led[6]` |
| L5 | JA2 | **A3** | `pmod_led[4]` |
| L3 | JA3 | **J3** | `pmod_led[2]` |
| L1 | JA4 | **B5** | `pmod_led[0]` |
| GND | JA5 | — | — |
| 3V3 | JA6 | — | — |
| L8 | JB1 | **C6** | `pmod_led[7]` |
| L6 | JB2 | **B6** | `pmod_led[5]` |
| L4 | JB3 | **C5** | `pmod_led[3]` |
| L2 | JB4 | **B7** | `pmod_led[1]` |
| GND | JB5 | — | — |
| 3V3 | JB6 | — | — |

The labels alternate between the rows, so the chaser jumps between JA and JB
on every step. That's expected.

Wire with the Basys 2 unplugged. The [Pmod DA4](../digilent_da4_wavegen/README.md)
on JC can stay plugged in.

## Building and running

- `make xilinx_ise_synth` in this directory synthesizes it for the
  XC3S100E-4CP132.
- **Full flow in ISE:** add `../iCESugar_led8/hdl/led8_demo.v` and
  `syn/led8_demo_sipeed_basys2.ucf`, and set the startup clock to JTAG Clock.
- **Program:** `djtgcfg prog -d Basys2 -i 0 -f led8_sipeed.bit`.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Chaser lights the LEDs out of order | A jumper on JB in the wrong place, or the JA row plugged in backwards (3V3 must be on JA6) |
| Module LEDs lit when the board's are off, and the reverse | Active-high LEDs on your module. Set `ACTIVE_LOW` to 0 in `led8_demo.v`. |

## Notes

- Sources: the PMOD_LEDx8 entry in the Sipeed wiki
  (`docs/hardware/en/tang/tang-PMOD/FPGA_PMOD.md` in
  [sipeed/sipeed_wiki](https://github.com/sipeed/sipeed_wiki)) and its photos;
  the `pmod_led` and `pmod_digitalTube-2bit` examples in
  [sipeed/TangPrimer-25K-example](https://github.com/sipeed/TangPrimer-25K-example).
- On 2026-11-14 the full ISE flow placed and routed the design in 79 of 960
  slices, with a worst path of 7.2 ns against the 20 ns clock constraint.
- **Hardware Verified (🔌), 2026-11-16** on the Basys 2 (XC3S100E-4CP132),
  wired by the silkscreen labels as above: the chaser sweeps L1 to L8 in order.

## Simulation

This unit runs `../iCESugar_led8/hvl/led8_demo_tb.sv` (see `NO_HVL.md`): `make verilator_all` passes in Verilator 5.48.
