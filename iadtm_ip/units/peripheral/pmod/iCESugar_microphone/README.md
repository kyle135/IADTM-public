# mic_level_demo: Basys 2 Sound-Level Meter with the MuseLab PMOD-Microphone

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that reads the
**MuseLab PMOD-Microphone v1.0**, a digital MEMS microphone with an **I2S** output.

The eight LEDs work as a **sound-level bar**, and the 7-segment display shows the
level (or the loudest sound so far) in hex. Clap, talk or whistle near the mic
and the bar moves.

The I2S receiver, `i2s_mic_rx`, is a separate module with no board-specific
logic, so other designs can reuse it.

## Files

| File | Purpose |
|---|---|
| `hdl/i2s_mic_rx.sv` | Reusable I2S master receiver: makes SCK and WS, returns 24-bit samples |
| `hdl/mic_level_demo.sv` | Top module: DC filter, level envelope, peak hold, LED bar, 7-segment |
| `hvl/mic_level_demo_tb.sv` | Self-checking bench with a model of the microphone |
| `syn/mic_level_demo_basys2.ucf` | Basys 2 pin constraints: clock, BTN0/BTN3, SW0, mic on Pmod JD, LEDs, 7-segment |
| `doc/pmod-microphone-v1.0.pdf` | The module's schematic (from the `wuxx/icesugar` GitHub repo) |
| `doc/MSM261S4030H0R.pdf` | Microphone datasheet (MEMSensing, V1.0) |
| `inc/mic_level_demo_filelist.mk`, `Makefile` | Repository build entry point |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- MuseLab **PMOD-Microphone v1.0** (12-pin, 2×6 header)

### About the module

From the schematic ([`doc/pmod-microphone-v1.0.pdf`](doc/pmod-microphone-v1.0.pdf))
and the datasheet ([`doc/MSM261S4030H0R.pdf`](doc/MSM261S4030H0R.pdf)):

- The microphone is a **MEMSensing MSM261S4030H0R**: omnidirectional, 24-bit I2S
  output, −26 dBFS sensitivity at 94 dB SPL, 61 dB SNR. It runs at 1.6–3.6 V, so
  it connects straight to the Basys 2's 3.3 V pins.
- **L/R is tied low** (10 kΩ to GND), so the mic sends its sample in the **left**
  half of each I2S frame, while WS is low.
- **EN is tied high** (10 kΩ to 3V3), so the mic is always on.
- **SD has a 100 kΩ pull-down**, because the mic tri-states SD outside its half
  of the frame. All three signal lines have 100 Ω series resistors.
- The FPGA has to supply both clocks: SCK at **1.0–4.0 MHz** (normal mode;
  150–800 kHz selects low-power mode) and WS = SCK / 64.

**Module header J1** (pin numbers as printed in the schematic):

```
   pin 1  WS    ● ●  pin 12 NC
   pin 2  NC    ● ●  pin 11 NC
   pin 3  SD    ● ●  pin 10 NC
   pin 4  SCK   ● ●  pin 9  NC
   pin 5  GND   ● ●  pin 8  GND
   pin 6  3V3   ● ●  pin 7  3V3      ← power end, same on both rows
```

All three signals are on the **pin 1–6 row**. The other row carries only power,
which is why it reads `NC NC NC NC GND VCC` on the board.

## Wiring

The pin 1–6 row goes to Pmod header **JD**, pin 1 to JD1. The NC/GND/3V3 row can
sit in **JC** to hold the board steady; it carries no signals, and nothing in the
design uses JC.

```
            PMOD-Microphone J1                         Basys 2
   ┌─────────────────────────────────────┐
   │  1 WS            ◄──────────────────┼──────────── JD1  (C12) o_mic_ws
   │  2 NC                               │             JD2  (A13) unused
   │  3 SD            ───────────────────┼───────────► JD3  (C13) i_mic_sd
   │  4 SCK           ◄──────────────────┼──────────── JD4  (D12) o_mic_sck
   │  5 GND           ───────────────────┼──────────── JD5  GND
   │  6 3V3           ◄──────────────────┼──────────── JD6  3.3 V
   └─────────────────────────────────────┘
     Pins 7-12 (NC, NC, NC, NC, GND, 3V3) may sit in JC; they carry no signals.
```

### Connection table

| Module pin | Signal | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|
| 1 | WS (word select) | **JD1** | C12 | `o_mic_ws` |
| 2 | NC | JD2 | A13 | — |
| 3 | SD (serial data) | **JD3** | C13 | `i_mic_sd` |
| 4 | SCK (bit clock) | **JD4** | D12 | `o_mic_sck` |
| 5 | GND | **JD5** | — | — |
| 6 | 3V3 | **JD6** | — | — |

> **Check the direction before powering up.** Module pin 1 (WS) must be on JD1
> and pin 6 (3V3) on JD6. Reversed, JD6's 3.3 V lands on WS and the FPGA's WS
> output drives the mic's 3V3 rail. Pin 1 is usually the square pad on the back;
> with the board unpowered, a multimeter shows continuity from pin 6 to pin 7
> (both 3V3).

> **Sharing JD:** [iCESugar_sd_reader](../iCESugar_sd_reader/README.md),
> [sipeed_sd_reader](../sipeed_sd_reader/README.md) and
> [joystick_xy](../joystick_xy/README.md) also use JD. To wire two at once, move
> one to a free header and edit its `.ucf`.

## Building and running

From this directory, with ISE 14.7, `sv2v` 0.0.13 and Digilent Adept installed:

```
make xilinx_ise_bit       # sv2v -> XST -> NGDBuild -> MAP -> PAR -> TRCE -> BitGen
make xilinx_ise_program   # djtgcfg prog -d Basys2 -i 0 (FPGA, not the Platform Flash)
```

`xilinx_ise_bit` uses `syn/mic_level_demo_basys2.ucf` and writes
`.xilinx_ise_synth/mic_level_demo/mic_level_demo.bit`, with BitGen's
`-g StartupClk:JtagClk` as JTAG programming requires. `xilinx_ise_program` loads
it over the board's USB/JTAG port; the image is lost at power-off.

Then set **SW0 down** and talk near the mic: the LEDs light from LD0 upwards,
and the display shows a changing hex level.

## Reading the outputs

### LEDs: level bar

LD*k* lights when the level envelope is at least 2^(11+k), so each LED is one
6 dB step. The dB SPL column uses the datasheet sensitivity (−26 dBFS at 94 dB SPL)
and is a rough guide only.

| LED | Envelope ≥ | dBFS | ≈ dB SPL | Typical sound |
|---|---|---|---|---|
| LD0 | 0x000800 | −72 | 48 | quiet room, someone talking across it |
| LD1 | 0x001000 | −66 | 54 | |
| LD2 | 0x002000 | −60 | 60 | normal speech at 1 m |
| LD3 | 0x004000 | −54 | 66 | |
| LD4 | 0x008000 | −48 | 72 | raised voice |
| LD5 | 0x010000 | −42 | 78 | |
| LD6 | 0x020000 | −36 | 84 | shouting, clap at arm's length |
| LD7 | 0x040000 | −30 | 90 | loud clap close to the mic |

The envelope jumps up instantly and falls back with a time constant of about
84 ms, so the bar follows speech but doesn't flicker.

### 7-segment display

| SW0 | Display | DP (rightmost digit) |
|---|---|---|
| down | Level envelope, bits [23:8], in hex | off |
| up | **Peak hold**, the loudest sample since BTN0, bits [23:8], in hex | **on** |

The display updates about six times a second. A reading of `0010` is
0x001000 (LD1); `0400` is 0x040000 (LD7); `7FFF` is full scale.

### Buttons

| Button | Action |
|---|---|
| BTN0 | Clear the peak hold |
| BTN3 | Reset the whole design |

## How the design works

```
            i2s_mic_rx                         mic_level_demo
  JD4 SCK ◄─ ÷16 ──┐
  JD1 WS  ◄─ ÷64 ──┤   24-bit     ┌──────────┐   ┌──────┐   ┌──────────┐
  JD3 SD  ─► 2-FF ─┴─► shift ───► │ DC block │─► │ |y|  │─┬►│ envelope │─► LED bar
             sync      register   │ HPF ~8Hz │   └──────┘ │ └──────────┘    7-seg
                       (left slot)└──────────┘            └►  peak hold ──► 7-seg
```

- **Clocks.** `i2s_mic_rx` divides the 50 MHz clock by 16 for SCK (3.125 MHz,
  within the datasheet's 1.0–4.0 MHz normal-mode range). WS toggles every 32 SCK
  cycles, so fs = 3.125 MHz / 64 = **48.8 kHz**. WS changes on the SCK falling
  edge.
- **Receiving.** SD passes through two flip-flops (it is asynchronous to the FPGA
  clock) and is sampled at each SCK rising edge. With L/R low, the mic sends the
  24-bit, MSB-first, two's-complement word in SCK cycles 1–24 after WS goes low.
  One SCK late, as standard I2S requires. `o_sample_valid` pulses once a frame.
  Set `CHANNEL = 1` for a mic with L/R tied high.
- **DC block.** MEMS mics have a DC offset. A one-pole high-pass filter
  (`dc += (x − dc) / 2^10`, corner about 7.6 Hz) removes it, so a quiet room reads
  close to zero.
- **Level.** The filtered sample's magnitude feeds a peak envelope: instant
  attack, release `env −= env / 2^12` (minimum step 1, never below zero), and a
  peak-hold register cleared by BTN0.
- **Reset.** The FPGA powers up with every flip-flop at zero. A 4-bit counter
  then holds the design in reset for 15 clocks, and again whenever BTN3 is
  pressed. All other logic uses the repository's synchronous active-low reset.

### Parameters (`mic_level_demo`)

| Parameter | Default | Meaning |
|---|---|---|
| `CLK_DIV` | 16 | Clock cycles per SCK (even, ≥ 8). 16 gives 3.125 MHz at 50 MHz. Keep SCK within 1.0–4.0 MHz. |
| `DC_SHIFT` | 10 | DC-filter strength: corner ≈ fs / (2π · 2^N) |
| `DECAY_SHIFT` | 12 | Envelope release: time constant ≈ 2^N samples |
| `HOLD_BITS` | 23 | Display updates every 2^N clocks (2^23 at 50 MHz ≈ 168 ms) |

`i2s_mic_rx` takes `CLK_DIV` and `CHANNEL` (0 = left/L/R low, 1 = right/L/R high).

## Verification

`hvl/mic_level_demo_tb.sv` is a self-checking bench. It includes a model of the
MSM261S4030H0R that behaves like the datasheet: it samples WS on SCK rising
edges, starts its word one SCK after a WS change, drives SD 15 ns after each
falling edge, and leaves SD to the pull-down outside its 24 bits. Every word the
model sends is checked bit-exact against what `i2s_mic_rx` receives.

The bench shortens the DUT's time constants (`DC_SHIFT = 6`, `DECAY_SHIFT = 8`,
`HOLD_BITS = 12`) so it runs in under a minute. It checks:

| Check | Expected |
|---|---|
| Clock timing | SCK period = 16 clocks (320 ns); WS period = 64 SCK (20.48 µs) |
| Silence | LED bar stays dark |
| Sine, amplitude 196608, on a 2^20 DC offset | LED bar = `0x7F` (LD0–LD6) once the DC filter settles |
| Peak hold | Within 5% of 196608; shown on the display with SW0 up, DP lit |
| DC offset alone | LED bar goes dark again; BTN0 clears the peak hold |
| Data path | Full-scale (`800000`, `7FFFFF`), `FFFFFF`, `000001`, alternating patterns and 300 random words arrive bit-exact |

Run it from this directory:

```
make iverilog_all     # Icarus Verilog, about 40 s
make verilator_all    # Verilator 5 (needs --timing support)
make questa_all       # QuestaSim
```

Last result (2026-12-02, Icarus Verilog 12.0):
`SIMULATION PASS - 3184 samples exact, 3184 sent`.
The RTL is lint-clean under `verilator --lint-only -Wall` (checked 2026-12-01).

XST's netlist (`netgen -sim`, with the bench's parameters) was also run against
the RTL with a port-only bench on 2026-12-02: silence, a DC offset and the sine
give the same LED bar (`00`, `01`, `7F`) from both.

## Synthesis

ISE 14.7 (`make xilinx_ise_bit`, 2026-12-02) for the XC3S100E-4CP132: **203 / 960
slices (21%)**, 239 flip-flops, 358 LUTs at synthesis; no block RAM or
multipliers; all constraints met at 50 MHz (XST estimate 66.4 MHz).

**Hardware Verified (🔌), 2026-12-02** on the Basys 2 (XC3S100E-4CP132), wired as
above: the LED bar and the display follow sound at the mic. Recorded in the
[FPGA hardware test log](../../../../README.md#fpga-hardware-test-log).

XST 14.7 needed three source changes, each found on the board or in its report:

- `$clog2` in a parameter is a parse error, so `i2s_mic_rx` uses a local
  `clog2` function (the `seven_segment` form).
- A size cast of an integer (`DW'(CLK_DIV - 1)`) stays signed; sv2v emits it as a
  signed function and XST sign-extends it in the compare, so `c_fall` never fired
  and the receiver was optimised away. The compares use unsigned typed
  localparams.
- sv2v writes `'1` as `{N{1'sb1}}`, which XST compares the same way, so the
  display never updated; the hold counter compares with `{HOLD_BITS{1'b1}}`.

Yosys 0.30 (`synth_xilinx -family xc3se -top mic_level_demo`) maps the design to
about 280 LUTs and 260 flip-flops.

## Notes

- The module's pinout comes from MuseLab's schematic
  ([`doc/pmod-microphone-v1.0.pdf`](doc/pmod-microphone-v1.0.pdf), from the
  `wuxx/icesugar` GitHub repo, dated 2024-06-05). If your board is a different
  revision, check its pin labels.
- The datasheet lists SCK = 3.072 MHz and fs = 48 kHz as nominal; 3.125 MHz and
  48.8 kHz are within its 1.0–4.0 MHz range.
- The datasheet gives no start-up time. The DC filter absorbs whatever the mic
  outputs while it settles, so the bar may flash briefly after configuration or
  reset.
