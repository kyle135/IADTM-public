# da3_wavegen: Basys 2 Function Generator with a PmodDA3

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that turns
the **PmodDA3** into a small function generator. It outputs a **sine,
triangle, sawtooth or square wave** from about 119 Hz to 7.5 kHz, at 0–2.5 V
on the PmodDA3's SMA jack.

The PmodDA3 uses an Analog Devices **AD5541A**, a 16-bit digital-to-analog
converter (DAC) with a 2.5 V reference. The FPGA sends it 16-bit values over a
simple SPI-style link, 250,000 times per second.

## Files

| File | Purpose |
|---|---|
| `hdl/da3_wavegen.v` | Top module: phase accumulator, sine table, waveform select, DAC serial writer, 7-segment |
| `syn/da3_wavegen_basys2.ucf` | Basys 2 pin constraints: clock, buttons, switches, PmodDA3 on JB, LEDs, 7-segment |
| `inc/da3_wavegen_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- Digilent **PmodDA3** (AD5541A, 16-bit, 2.5 V reference)
- An oscilloscope with an **SMA** lead (or an SMA-to-BNC adapter), or a
  multimeter for the DC test
- No jumper wires needed: the PmodDA3 plugs straight in

## Wiring

The PmodDA3 is a standard 6-pin Pmod, so it plugs **directly into header JB**,
with the components facing up and pin 1 lined up with JB1.

```
                         PmodDA3                                 Basys 2
                ┌────────────────────────┐              ┌──────────────────────┐
   scope  ◄═════╡ SMA          J1 pin 1 ├── ~CS    ◄────┤ JB1  (C6)  da_cs_n   │
   0–2.5 V      │ (Vout)       J1 pin 2 ├── DIN    ◄────┤ JB2  (B6)  da_din    │
                │              J1 pin 3 ├── ~LDAC  ◄────┤ JB3  (C5)  da_ldac_n │
                │  AD5541A     J1 pin 4 ├── SCLK   ◄────┤ JB4  (B7)  da_sclk   │
                │  + 2.5 V ref J1 pin 5 ├── GND    ─────┤ JB5  GND             │
                │              J1 pin 6 ├── VCC    ◄────┤ JB6  3.3 V           │
                └────────────────────────┘              └──────────────────────┘
                                         (plugs straight in, no wires)
```

### Connection table

| PmodDA3 pin | Signal | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|
| 1 | ~CS (chip select, active low) | JB1 | **C6** | `da_cs_n` |
| 2 | DIN (serial data) | JB2 | **B6** | `da_din` |
| 3 | ~LDAC (load DAC, active low) | JB3 | **C5** ⚠️ | `da_ldac_n` |
| 4 | SCLK (serial clock) | JB4 | **B7** | `da_sclk` |
| 5 | GND | JB5 | — | — |
| 6 | VCC | JB6 (3.3 V) | — | — |

### ⚠️ About LDAC: A7 vs C5

The pin list this design started from put **LDAC_N on A7**. On the Basys 2,
**A7 is pushbutton BTN3** and header **JB3 is C5** (see the repository's
[`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf)). The other three pins (C6, B6, B7) are JB1, JB2
and JB4, so the UCF uses **C5** for LDAC.

- If you plug the PmodDA3 into JB and constrain LDAC to A7, the DAC's LDAC pin
  is left floating, and the output may not update.
- If your board's documentation shows a different pin for JB3, change that one
  line in `syn/da3_wavegen_basys2.ucf`.

### Pmod JB header map

```
   ┌───────┬───────┬───────┬───────┬───────┬───────┐
   │  JB1  │  JB2  │  JB3  │  JB4  │  GND  │  VCC  │
   │  C6   │  B6   │  C5   │  B7   │       │ 3.3V  │
   │ ~CS   │ DIN   │ ~LDAC │ SCLK  │  GND  │  VCC  │
   └───────┴───────┴───────┴───────┴───────┴───────┘
     pin1    pin2    pin3    pin4    pin5    pin6
```

> **Sharing JB with [ch376_writer](../ch376_writer/README.md):** the CH376S
> design also uses JB1 and JB2. If you want both connected at once, move one of them to another header
> and update its `.ucf`.

## Notes on safety

- Everything is 3.3 V logic. The PmodDA3 runs from the Pmod's 3.3 V supply,
  which is what Digilent recommends.
- The output can only swing **0 V to 2.5 V**, set by the module's 2.5 V
  reference.
- The AD5541A's output is **unbuffered**: it drives through about 6.25 kΩ. It
  works fine into a scope (1 MΩ) or a multimeter, but a low-impedance load
  (headphones, a 50 Ω scope input, a speaker) will pull the voltage down.
  Use an op-amp buffer if you need to drive a load.

## Building and running

1. **Project:** in Xilinx ISE, create a project for your Basys 2's FPGA
   (XC3S100E or XC3S250E, CP132 package), then add `hdl/da3_wavegen.v` and
   `syn/da3_wavegen_basys2.ucf`.
2. **Startup clock:** in *Generate Programming File → Properties → Startup
   Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Build** and program the `.bit` file with Digilent **Adept**.
4. Connect a scope to the SMA jack (1 MΩ input, DC coupling, about 0.5 V/div).

### Quick DC test with a multimeter

Before reaching for a scope, check the DAC with a multimeter on the SMA jack
(centre pin = output, shell = GND):

| Hold | Display | Expected reading |
|---|---|---|
| **BTN1** | `HALF` | about **1.25 V** |
| **BTN2** | `FULL` | about **2.5 V** |

If both readings are right, the wiring and serial link are working.

## Controls

### Waveform: SW7–SW6

| SW7 SW6 | Waveform | Display |
|---|---|---|
| 0 0 | Sine | `SinE` |
| 0 1 | Triangle | `tri` |
| 1 0 | Sawtooth (ramp up) | `SAu` |
| 1 1 | Square (50% duty) | `SquA` |

### Frequency: SW5–SW0

The six switches form a number **N** from 0 to 63. The output frequency is
**N × 119.2 Hz**.

| SW5–SW0 | N | Frequency |
|---|---|---|
| `000000` | 0 | Output frozen (DC) |
| `000001` | 1 | 119 Hz |
| `001000` | 8 | 954 Hz |
| `010000` | 16 | 1.91 kHz |
| `100000` | 32 | 3.81 kHz |
| `111111` | 63 | 7.51 kHz |

At higher frequencies each cycle has fewer samples (33 at 7.5 kHz), so the
sine will look more stepped. A small RC low-pass filter on the output smooths
that out.

### Buttons

| Button | While held |
|---|---|
| BTN1 | Output = mid-scale, 0x8000 (~1.25 V) |
| BTN2 | Output = full-scale, 0xFFFF (~2.5 V) |

LD7–LD0 mirror the switches.

## How the design works

```
         ┌──────────────────────────── da3_wavegen ─────────────────────────────┐
 SW5..0─►│  inc = N<<11 ─► phase accumulator (32-bit, +inc every 4 µs)          │
         │                          │                                           │
         │            ┌─────────────┼──────────────┬─────────────┐              │
         │            ▼             ▼              ▼             ▼              │
         │      sine table     triangle        sawtooth       square            │
         │      (256 pts)      (fold top bit)  (top 16 bits)  (top bit)         │
         │            └─────────────┴──────┬───────┴─────────────┘              │
 SW7..6─►│                         waveform mux ◄── BTN1 / BTN2 override        │
         │                                 │ 16-bit sample                      │
         │                                 ▼                                    │
         │                        DAC serial writer ────────────────────────────┼─► ~CS, DIN,
         │                        (12.5 MHz SCLK, 16 bits)                      │   SCLK
         │                        ~LDAC tied low ───────────────────────────────┼─► ~LDAC
         └──────────────────────────────────────────────────────────────────────┘
```

- **Phase accumulator (DDS):** a 32-bit counter that adds `inc` every sample.
  Its top bits sweep from 0 to full scale once per output cycle, so the
  frequency is `inc × 250 kHz / 2³²`. This is the standard "direct digital
  synthesis" method.
- **Waveforms:** all four come from the same phase value:
  - **Sine:** the top 8 bits index a 256-entry, 16-bit sine table.
  - **Triangle:** the top bit folds the ramp back down.
  - **Sawtooth:** the top 16 bits of the phase, used as-is.
  - **Square:** just the top bit.
- **DAC serial writer:** every 4 µs (200 clocks) it pulls ~CS low, sends 16
  bits MSB-first at 12.5 MHz, then raises ~CS. The AD5541A clocks in each bit
  on the rising edge of SCLK.
- **LDAC:** held low the whole time. With LDAC low, the AD5541A copies the new
  value to its output as soon as ~CS goes high. (Pulsing LDAC is only needed
  when several DACs must change at exactly the same moment.)

Output voltage for a 16-bit code `D`:

```
   Vout = 2.5 V × D / 65536        (≈ 38 µV per step)
```

### Using the DAC in your own design

To output any value, set `sample` to the 16-bit code you want. It will appear
at the output within 4 µs. For example, `16'h4000` gives about 0.625 V.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Output stuck at 0 V | PmodDA3 not seated, or plugged into the wrong header or upside down |
| Output stuck at one level, BTN1/BTN2 do nothing | ~LDAC not reaching the DAC. Check the C5 vs A7 note above. |
| `HALF` reads well below 1.25 V | Meter or scope input loading the unbuffered output. Use a 1 MΩ input. |
| Waveform looks right, frequency wrong | Basys 2 clock jumper not on 50 MHz |
| Waveform noisy or glitchy | Use the SMA jack and a short scope lead. Ground the scope to the board. |
| Display shows the mode but there's no output | Wrong pins in the UCF. Check against Digilent's master UCF. |

## Notes

- The pin numbers in `syn/da3_wavegen_basys2.ucf` match the repository's Basys 2
  constraints, [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
- `make xilinx_ise_synth` synthesizes the design with ISE 14.7 XST for the
  board's XC3S100E-4CP132. On 2026-11-13 the full ISE flow (XST through
  BitGen, with the UCF) placed and routed it in 104 of 960 slices and 1 of 4 block RAMs (the sine table), with
  a worst path of 6.7 ns against the 20 ns clock constraint.
- The design has not been simulated or tested on hardware.
