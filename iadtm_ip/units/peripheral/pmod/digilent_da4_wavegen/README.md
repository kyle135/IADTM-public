# digilent_da4_wavegen: Basys 2 Eight-Channel Signal Generator with a Pmod DA4

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that drives
all eight outputs of a Digilent **Pmod DA4**. Each output can carry a sine,
triangle, sawtooth or square wave, or a fixed DC level, from 0 to 2.5 V. Each
channel updates about 39,000 times per second.

The Pmod DA4 uses an Analog Devices **AD5628**: eight 12-bit
digital-to-analog converters (DACs) with an internal 2.5 V full-scale
reference. The FPGA sends it one 32-bit command per channel over an SPI link.

## Files

| File | Purpose |
|---|---|
| `hdl/da4_wavegen.v` | Top module: DAC start-up, phase accumulator, sine table, per-channel waveform select, SPI writer, 7-segment |
| `syn/da4_wavegen_basys2.ucf` | Basys 2 pin constraints: clock, buttons, switches, Pmod DA4 on JC, LEDs, 7-segment |
| `inc/digilent_da4_wavegen_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- Digilent **Pmod DA4** (AD5628, 8 channels, 12-bit, 0–2.5 V)
- A multimeter, and an oscilloscope for the waveforms
- No jumper wires needed: the Pmod DA4's J1 connector is a standard 6-pin Pmod

## Wiring

Plug the Pmod DA4's **J1** connector **straight into header JC**, with pin 1
on JC1. JC is free in the other designs that use JA and JB, so the
[Pmod OLEDrgb](../digilent_oledrgb/README.md) wiring can stay in place.

```
             Pmod DA4 J1                        Basys 2
   ┌──────────────────────────────┐
   │  1 ~SYNC  ◄──────────────────┼──────────── JC1  (A9)  da_sync_n
   │  2 DIN    ◄──────────────────┼──────────── JC2  (B9)  da_din
   │  3 NC                        ┼──────────── JC3  (A10) unused
   │  4 SCLK   ◄──────────────────┼──────────── JC4  (C9)  da_sclk
   │  5 GND    ───────────────────┼──────────── JC5  GND
   │  6 VCC    ◄──────────────────┼──────────── JC6  3.3 V
   └──────────────────────────────┘

   Plugs straight into JC. The eight outputs A-H are on the module's J2.
```

### Connection table

| DA4 J1 pin | Signal | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|
| 1 | ~SYNC (chip select, active low) | JC1 | **A9** | `da_sync_n` |
| 2 | DIN (serial data in) | JC2 | **B9** | `da_din` |
| 3 | NC | JC3 | A10 | — |
| 4 | SCLK (serial clock) | JC4 | **C9** | `da_sclk` |
| 5 | GND | JC5 | — | — |
| 6 | VCC | JC6 (3.3 V) | — | — |

The eight analog outputs, A to H, and ground are on the module's output
header, **J2**. Check the module's silkscreen or Digilent's reference manual
for which J2 pin carries which channel. The staircase mode below also
identifies each channel with a multimeter.

## Notes on safety

- Everything is 3.3 V logic, powered from the Basys 2's Pmod supply.
- The outputs only swing **0 V to 2.5 V**. The AD5628's outputs are
  buffered, so a multimeter, a scope, or a few-kΩ load is fine.
- Don't drive the J2 output pins from anything else.

## Building and running

1. **From the repository:** `make xilinx_ise_synth` in this directory
   synthesizes the design for the XC3S100E-4CP132.
2. **Full flow in ISE:** create a project for your Basys 2's FPGA (XC3S100E
   or XC3S250E, CP132 package), then add `hdl/da4_wavegen.v` and
   `syn/da4_wavegen_basys2.ucf`. In *Generate Programming File → Properties →
   Startup Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Program** the `.bit` file with Digilent Adept, or with
   `djtgcfg prog -d Basys2 -i 0 -f da4_wavegen.bit`.

The AD5628's internal reference is off when it powers up, and the design turns
it on 10 ms after the FPGA starts. If you plug the module in after
programming, press **BTN0** so the design sends the start-up commands again.
Until then, the outputs stay near 0 V.

### Quick DC test with a multimeter

Set **SW7 SW6 = 1 0** (staircase). Each channel then sits at its own level,
which also tells you which J2 pin is which:

| Channel | A | B | C | D | E | F | G | H |
|---|---|---|---|---|---|---|---|---|
| Expected | 0.25 V | 0.50 V | 0.75 V | 1.00 V | 1.25 V | 1.50 V | 1.75 V | 2.00 V |

Holding **BTN1** (`HALF`) should put every channel at about **1.25 V**, and
**BTN2** (`FULL`) at about **2.5 V**.

## Controls

### Mode: SW7–SW6

| SW7 SW6 | Mode | Display | Outputs |
|---|---|---|---|
| 0 0 | Eight-phase sine | `SinE` | A sine on every channel. B is 45° behind A, C is 90° behind A, and so on to H at 315°. |
| 0 1 | Shapes | `ShAP` | A sine, B triangle, C sawtooth (ramp up), D square. E–H are A–D upside down. |
| 1 0 | Staircase | `StEP` | DC: A 0.25 V, B 0.50 V, … H 2.00 V |
| 1 1 | DC level | `dC` + N in hex | DC: every channel at N × 39 mV, from SW5–SW0 |

### Frequency: SW5–SW0

In modes 0 0 and 0 1, the six switches form a number **N** from 0 to 63, and
the output frequency is **N × 9.54 Hz**:

| SW5–SW0 | N | Frequency |
|---|---|---|
| `000000` | 0 | Output frozen |
| `000001` | 1 | 9.5 Hz |
| `001010` | 10 | 95 Hz |
| `110100` | 52 | 496 Hz |
| `111111` | 63 | 601 Hz |

Each channel gets about 39,000 samples per second, so even at 601 Hz each
cycle has 65 steps.

### Buttons

| Button | Effect |
|---|---|
| BTN0 | Press to re-initialise the DAC: reset, internal reference on, clear code 0 |
| BTN1 | While held: every channel mid-scale, code 2048 (~1.25 V) |
| BTN2 | While held: every channel full-scale, code 4095 (~2.5 V) |

LD7–LD0 mirror the switches.

## How the design works

```
         ┌──────────────────────────── da4_wavegen ──────────────────────────────┐
 SW5..0─►│ inc = N<<20 ─► phase accumulator (32-bit, +inc every 25.6 us)          │
         │                          │                                            │
         │     per channel k: phase - k x 45° ─► sine table (256 x 12-bit)       │
         │                    triangle / sawtooth / square from the phase        │
         │                    staircase / DC from constants or switches          │
 SW7..6─►│                          ▼ 12-bit code for channel k                  │
         │ 32-bit word {cmd 3, channel k, code} ─► SPI writer (12.5 MHz) ────────│─► ~SYNC, DIN, SCLK
         └───────────────────────────────────────────────────────────────────────┘
```

- **Start-up:** 10 ms after configuration, and again when BTN0 is pressed, the
  design sends three commands: `07000000` (reset), `08000001` (internal
  reference on) and `05000000` (clear code 0). The order follows the demo in
  Digilent's PmodDA4 driver.
- **Channel words:** after that, it sends one 32-bit word every 3.2 µs, cycling
  through channels A to H. Each word is `{4'b0000, command 4'b0011, channel,
  12-bit code, 8'h00}`. Command `0011` writes the code and updates that
  channel's output straight away, as Digilent's driver does. A full round of
  eight channels takes 25.6 µs (39,062.5 rounds per second).
- **SPI timing:** ~SYNC goes low, then 32 bits go out MSB first. DIN changes
  on each rising edge of SCLK, and the AD5628 samples it on the falling edge.
  That is SPI mode 1, which Digilent's driver also uses. ~SYNC goes high 80 ns
  after the 32nd falling edge and stays high for 520 ns.
- **Phase accumulator (DDS):** once per round, a 32-bit phase advances by
  `inc = N << 20`. The frequency is `inc × 39,062.5 / 2³²`, or N × 9.537 Hz.
  In the eight-phase mode, channel k reads the sine table at `phase − k × 2²⁹`,
  which puts it k × 45° behind channel A.

Output voltage for a 12-bit code `D`:

```
   Vout = 2.5 V × D / 4096        (about 0.61 mV per step)
```

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| All outputs near 0 V, display shows the mode | Internal reference never turned on: the module was plugged in after programming. Press BTN0. |
| All outputs near 0 V even after BTN0 | Module not seated, in the wrong header, or upside down. Pin 1 goes on JC1. |
| Staircase levels in the wrong order | Reading the wrong J2 pins. Use the staircase levels to label them. |
| Waveforms right, frequency wrong | Basys 2 clock jumper not on 50 MHz |
| Sine looks stepped | Expected at high N. A small RC low-pass filter smooths it. |

## Notes

- The pin numbers in `syn/da4_wavegen_basys2.ucf` match the repository's
  Basys 2 constraints,
  [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf),
  and every pin is set to LVCMOS33.
- The command format, start-up commands, SPI mode, 2.5 V full scale, and J1
  pinout (SPI on the top row) come from Digilent's PmodDA4 driver and Vivado
  hierarchy in
  [vivado-hierarchies](https://github.com/Digilent/vivado-hierarchies/tree/master/PmodDA4)
  (`PmodDA4.c`, `PmodDA4.h`, `bd.tcl`).
- On 2026-11-14 the full ISE flow (XST through BitGen, with the UCF) placed and
  routed the design in 161 of 960 slices and 1 of 4 block RAMs (the sine
  table), with a worst path of 8.5 ns against the 20 ns clock constraint.
- A scratch Verilator simulation with an AD5628 input model checked:
  - the start-up delay and the order of the three start-up commands;
  - channel order, word spacing, 32 bits per word, and DIN stable at each
    falling edge;
  - the staircase, DC and HALF/FULL codes;
  - the inverted E–H channels and the square wave;
  - sine frequency (601 Hz at N = 63) and the 45° channel spacing;
  - the BTN0 re-initialisation.

  The bench is not checked in.
- The design has not been tested on hardware.

## Simulation

`hvl/da4_wavegen_tb.sv` (`make verilator_all`, passes in Verilator 5.48) checks the 10 ms start-up silence, the reset, reference and clear-code words, channels A..H in turn 160 clocks apart, the staircase and DC codes, the BTN1/BTN2 levels, the four shapes with E..H inverted, and BTN0 re-initialisation. It found that BTN0 pressed during a channel word skipped the reset word; fixed 2026-12-08 (the request is applied at the slot boundary).
