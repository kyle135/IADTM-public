# non_commensurate_sample_mapper (dds)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

The **non_commensurate_sample_mapper** is a Direct Digital Synthesis (dds) engine that generates GPS L1 C/A and P-code carrier waveforms at a non-commensurate sample rate for transmission over a JESD204B SerDes interface. It accepts baseband I/Q symbol streams (spread-spectrum chip data), maps them to the appropriate waveform (sine, cosine, or their combinations), and produces 16 time-interleaved 16-bit samples per 375 MHz frame clock — yielding an effective output rate of **6 GS/s**.

The design solves the fundamental challenge of generating a 1.575420 GHz GPS L1 carrier at a sample rate that is **not an integer multiple** of the carrier frequency (~3.81 samples/wave), requiring a 48-bit phase accumulator for sub-LSB accuracy across billions of samples.

## Architecture

```mermaid
block-beta
  columns 5

  block:INPUTS:1
    columns 1
    I["P BaseBand\n(I Symbol)"]
    Q["C/A BaseBand\n(Q Symbol)"]
    CFG["Config\ntone_enable\ntone_select"]
    SYMCLK["Symbol Clock\n200 MHz"]
    FCCLK["Frame Clock\n375 MHz"]
  end

  block:SI:1
    columns 1
    SI_TITLE["symbol_interface"]
    SI_MAP["I/Q → 3-bit\nWaveform Code"]
    SI_FIFO["Async FIFO\n128-deep CDC"]
    SI_BUF["Symbol Prefetch\n(one ahead)"]
  end

  block:PA:1
    columns 1
    PA_TITLE["phase_accumulator"]
    PA_ACC["16 × 48-bit\nAccumulators"]
    PA_IDX["12-bit LUT\nIndex Extract"]
  end

  block:WM:1
    columns 1
    WM_TITLE["wave_mux"]
    WM_ROM["8 × 4096\nWaveform ROMs"]
    WM_WAVE["Wave counter\nChip Detect"]
    WM_MUX["Waveform\nMux"]
  end

  block:OUTPUT:1
    columns 1
    JESD["JESD204B\nSerDes\n8 Lanes"]
    DAC["axis_fc_data\n256 bits\n16×16-bit"]
  end

  I --> SI_MAP
  Q --> SI_MAP
  CFG --> SI_MAP
  SI_MAP --> SI_FIFO
  SI_FIFO --> SI_BUF
  SI_BUF --> WM_MUX
  PA_ACC --> PA_IDX
  PA_IDX --> WM_ROM
  WM_ROM --> WM_MUX
  WM_WAVE --> WM_MUX
  WM_MUX --> JESD
```

### Sub-Modules

| Module | File | Description |
|---|---|---|
| `non_commensurate_sample_mapper` | [hdl/dds.sv](hdl/dds.sv) | Top-level: instantiates and wires the three sub-modules |
| `symbol_interface` | [hdl/symbol_interface.sv](hdl/symbol_interface.sv) | Cross-clock-domain symbol interface; maps I/Q chips to 3-bit waveform codes via an async FIFO, and fetches one symbol ahead for the wave mux |
| `phase_accumulator` | [hdl/phase_accumulator.sv](hdl/phase_accumulator.sv) | 16 parallel 48-bit phase accumulators producing 12-bit LUT indices each clock |
| `wave_mux` | [hdl/wave_mux.sv](hdl/wave_mux.sv) | 8-waveform ROM LUT lookup, wave-counting chip-transition detection, and final JESD sample muxing |
| `NonCommensurateSampleMapperHDL_pkg` | [hdl/dds_hdl_pkg.sv](hdl/dds_hdl_pkg.sv) | Auto-generated package with computed JESD/GPS/DSP constants |

### External Dependencies

| Module | Source | Usage |
|---|---|---|
| `AsynchronousFIFO` | Workspace IP (`units/FIFO/AsynchronousFIFO`) | Symbol clock-to-frame-clock domain crossing in `symbol_interface` |
| `axis_register` | Third-party IP (Alex Forencich verilog-axis) | AXI-Stream pipeline register in `wave_mux`; replaced by the in-tree `axis_buffer` |

## Signal Description

### Clock & Reset

| Signal | Direction | Width | Description |
|---|---|---|---|
| `axis_sym_clk` | Input | 1 | Symbol-domain clock (200 MHz) |
| `axis_sym_rst` | Input | 1 | Symbol-domain reset (active-high) |
| `axis_fc_clk` | Input | 1 | JESD frame clock (375 MHz) |
| `axis_fc_rst` | Input | 1 | JESD frame reset (active-high) |

### Control

| Signal | Direction | Width | Description |
|---|---|---|---|
| `arm` | Input | 1 | Master enable — begins signal generation when asserted |
| `tone_enable` | Input | 1 | When high, plays back a test tone instead of modulated GPS data |
| `tone_select` | Input | 2 | Selects which test tone waveform: `00`=+SIN, `01`=-SIN, `10`=+COS, `11`=-COS |
| `tone_load` | Input | 1 | Single-cycle pulse to latch `tone_enable` and `tone_select` |

### AXI-Stream In-Phase Symbol Input

| Signal | Direction | Width | Description |
|---|---|---|---|
| `axis_sym_i_ena` | Input | 1 | Enable I-channel symbol transmission (P-code XOR LNAV) |
| `axis_sym_i_ready` | Output | 1 | Backpressure: target ready to accept I symbol |
| `axis_sym_i_valid` | Input | 1 | I symbol is valid on this clock |
| `axis_sym_i_sop` | Input | 1 | Start of packet: the symbol accepted with it is the first chip of the epoch (see [Start of Packet](#start-of-packet)) |
| `axis_sym_i_data` | Input | 1 | I symbol value (1 bit per chip) |

### AXI-Stream Quadrature Symbol Input

| Signal | Direction | Width | Description |
|---|---|---|---|
| `axis_sym_q_ena` | Input | 1 | Enable Q-channel symbol transmission (C/A XOR LNAV) |
| `axis_sym_q_ready` | Output | 1 | Backpressure: target ready to accept Q symbol |
| `axis_sym_q_valid` | Input | 1 | Q symbol is valid on this clock |
| `axis_sym_q_sop` | Input | 1 | Start of packet; either channel's marker is enough |
| `axis_sym_q_strobe` | Input | 1 | Q symbol rate strobe (1/10th of I rate for C/A code) |
| `axis_sym_q_data` | Input | 1 | Q symbol value (1 bit per chip) |

### AXI-Stream JESD Output

| Signal | Direction | Width | Description |
|---|---|---|---|
| `axis_fc_ready` | Input | 1 | JESD SerDes is ready to accept a frame |
| `axis_fc_valid` | Output | 1 | Output frame is valid |
| `axis_fc_sop` | Output | 1 | High for one frame per packet: the frame in which its first symbol starts |
| `axis_fc_data` | Output | 256 | 16 x 16-bit time-interleaved samples (`J_FCbps` bits) |

## Waveform Encoding

The I/Q symbol pair is encoded into a 3-bit waveform select code:

| Code | Binary | Waveform | Mode |
|---|---|---|---|
| `PSIN_PCOS` | `011` | +sin(x) + cos(x) | GPS (I=1, Q=1) |
| `PSIN_NCOS` | `010` | +sin(x) - cos(x) | GPS (I=1, Q=0) |
| `NSIN_PCOS` | `001` | -sin(x) + cos(x) | GPS (I=0, Q=1) |
| `NSIN_NCOS` | `000` | -sin(x) - cos(x) | GPS (I=0, Q=0) |
| `PSIN` | `100` | +sin(x) | Test tone |
| `NSIN` | `101` | -sin(x) | Test tone |
| `PCOS` | `110` | +cos(x) | Test tone |
| `NCOS` | `111` | -cos(x) | Test tone |

For GPS waveforms, the combined waveforms are scaled by $\frac{1}{\sqrt{2}} \approx 0.7071$ to maintain constant envelope amplitude.

```mermaid
flowchart TD
    subgraph Symbol Encoding
        IQ["I/Q Symbol Pair"] --> D1{I_ena & Q_ena?}
        D1 -->|Both| GPS["GPS Mode"]
        D1 -->|I only| TONE_I["I Tone Mode"]
        D1 -->|Q only| TONE_Q["Q Tone Mode"]

        GPS --> D2{I, Q values}
        D2 -->|"I=1, Q=1"| W011["011: +SIN+COS"]
        D2 -->|"I=1, Q=0"| W010["010: +SIN-COS"]
        D2 -->|"I=0, Q=1"| W001["001: -SIN+COS"]
        D2 -->|"I=0, Q=0"| W000["000: -SIN-COS"]

        TONE_I --> D3{I value}
        D3 -->|"I=1"| W100["100: +SIN"]
        D3 -->|"I=0"| W101["101: -SIN"]

        TONE_Q --> D4{Q value}
        D4 -->|"Q=1"| W110["110: +COS"]
        D4 -->|"Q=0"| W111["111: -COS"]
    end
```

## Key Parameters

### JESD204B

| Parameter | Default | Description |
|---|---|---|
| `J_LR` | 15,000,000,000 | JESD line rate (15 Gbps per lane) |
| `J_M` | 1 | Number of converters |
| `J_S` | 16 | Samples per frame clock |
| `J_N` | 16 | Sample resolution (bits) |
| `J_L` | 8 | Number of SerDes lanes |
| `J_FC` | 375,000,000 | Frame clock frequency (Hz) |
| `J_FCbps` | 256 | Total bits per frame clock ($J_{Np} \times J_S$) |
| `J_E8B10B` | 1.25 | 8B/10B encoding overhead factor |

### GPS L1

| Parameter | Default | Description |
|---|---|---|
| `G_Wps` | 1,575,420,000 | L1 carrier frequency (Hz) |
| `G_CR` | 10,230,000 | P-code chip rate (chips/s) |
| `G_WpC` | 154 | Waves per chip ($G_{Wps} / G_{CR}$) |
| `G_SpW` | ~3.8085 | Samples per wave ($J_{SPS} / G_{Wps}$) |
| `G_CpC` | ~36.66 | Frame clocks per chip |

### Phase Accumulator / DSP

| Parameter | Default | Description |
|---|---|---|
| `A_PAW` | 48 | Phase accumulator width (bits) |
| `A_PAS` | $2^{48}$ | Phase accumulator max value |
| `A_LAW` | 12 | LUT address width (bits) |
| `A_LAS` | 4,096 | LUT depth (entries per waveform) |
| `A_PGpWS` | 73,906,884,634,916 | Phase increment per sample (48-bit fixed-point) |
| `A_A` | 32,767 | Waveform amplitude ($2^{15}-1$) |

## Theory of Operation

### Phase Accumulation

Each frame clock, 16 parallel phase accumulators advance by their respective strides:

$$\phi_i[n] = \phi_{15}[n-1] + (i+1) \times \Delta\phi$$

where $\Delta\phi$ = `A_PGpWS` is the per-sample phase increment. All accumulators chain from the last sample of the previous clock ($\phi_{15}$) to maintain inter-sample coherence. The top 12 bits of each 48-bit accumulator form the LUT address:

$$\text{LUT\_index}_i = \phi_i[47:36]$$

### Wave Counting & Chip Transitions

The `wave_mux` detects wave completions by monitoring the MSB of consecutive LUT indices — when it transitions from 1 to 0, one full wave has elapsed. A running wave counter tracks how many waves have been emitted in the current chip. When the count reaches `G_WpC` (154), the module asserts `wave_next`, signaling a chip transition. At that boundary, the waveform mux switches from the current symbol's LUT to the next symbol's LUT for the affected samples within the 16-sample frame.

### Waveform LUT ROMs

Eight pre-computed waveform ROMs (4,096 entries x 16 bits each) are loaded at elaboration from `.vh` hex files:

| File | Waveform |
|---|---|
| `inc/psin.vh` | $A \cdot \sin(x)$ |
| `inc/nsin.vh` | $-A \cdot \sin(x)$ |
| `inc/pcos.vh` | $A \cdot \cos(x)$ |
| `inc/ncos.vh` | $-A \cdot \cos(x)$ |
| `inc/psin_pcos.vh` | $\frac{A}{\sqrt{2}} \cdot [\sin(x) + \cos(x)]$ |
| `inc/psin_ncos.vh` | $\frac{A}{\sqrt{2}} \cdot [\sin(x) - \cos(x)]$ |
| `inc/nsin_pcos.vh` | $\frac{A}{\sqrt{2}} \cdot [-\sin(x) + \cos(x)]$ |
| `inc/nsin_ncos.vh` | $\frac{A}{\sqrt{2}} \cdot [-\sin(x) - \cos(x)]$ |

### Clock Domain Crossing

Symbol data arrives at the 200 MHz symbol clock and must be consumed at the 375 MHz frame clock. The `symbol_interface` uses a 128-deep `AsynchronousFIFO` (gray-code pointers) to safely cross clock domains, and fetches one symbol ahead on the frame clock. At a chip boundary the wave mux moves to that symbol; if none has arrived, the current symbol is repeated for another chip. Nothing is accepted (`axis_sym_*_ready` is low) until the FIFO is out of reset, three symbol clocks after `arm` rises.

```mermaid
flowchart LR
    subgraph SYM_CLK ["Symbol Clock Domain — 200 MHz"]
        direction TB
        I_SYM["I Symbol\nAXI-Stream"] --> TONE_MUX{"Tone\nEnabled?"}
        Q_SYM["Q Symbol\nAXI-Stream"] --> TONE_MUX
        TONE_CFG["Tone Config\ntone_select"] --> TONE_MUX
        TONE_MUX --> ENCODE["Symbol\nEncoder\n3-bit code"]
        ENCODE --> WR_FIFO["FIFO Write\n4-bit: sop + code"]
    end

    subgraph CDC ["Clock Domain Crossing"]
        direction TB
        ASYNC_FIFO["AsynchronousFIFO\nW=4, D=128\nGray-code Ptrs"]
    end

    subgraph FC_CLK ["Frame Clock Domain — 375 MHz"]
        direction TB
        RD_FIFO["FIFO Read\nPrefetch"] --> CURR_NEXT["curr_symbol\nnext_symbol\nRegisters"]
        CURR_NEXT --> OUT["axis_fc_s_curr\naxis_fc_s_next\nto wave_mux"]
    end

    WR_FIFO --> ASYNC_FIFO
    ASYNC_FIFO --> RD_FIFO
```

### Start of Packet

- The symbol accepted in the same clock as `axis_sym_i_sop` or `axis_sym_q_sop` is the first symbol of the packet. It is transmitted like any other.
- A marker raised while ready is high but no I symbol is valid is kept for the next symbol.
- `axis_fc_sop` is high for one accepted frame per packet. The chip boundary usually falls inside that frame, so its first samples can still belong to the previous symbol.
- In tone mode every symbol clock writes a tone symbol, and a marker goes with the one written in its clock.

## Pipeline Stages

The `wave_mux` implements a multi-stage synchronous pipeline at the frame clock:

| Stage | Operation |
|---|---|
| **1** | Detect wave boundaries (MSB rollover); ROM read of all 8 waveforms for 16 phase indices |
| **2** | Accumulate per-sample wave counts across the 16-sample frame; pipeline ROM outputs |
| **3** | Update running wave counter; determine which samples hit chip transition (`wave_next`) |
| **4** | Waveform mux — select current or next waveform based on `wave_next` per sample |
| **5** | Final output mux — select the correct waveform bus based on `axis_fc_s_curr`; pack into JESD frame; register through `axis_register` skid buffer |

```mermaid
flowchart LR
    subgraph S1 ["Stage 1"]
        direction TB
        PHASE["16 × Phase\nIndices"] --> DETECT["MSB Rollover\nDetection"]
        PHASE --> ROM["8 × ROM Read\n16 addresses"]
    end

    subgraph S2 ["Stage 2"]
        direction TB
        DETECT2["wave_change_r"] --> COUNT["Per-Sample\nWave Count\nAccumulation"]
        ROM2["ROM Pipeline\nRegisters"]
    end

    subgraph S3 ["Stage 3"]
        direction TB
        COUNT2["Running Wave\nCounter Update"] --> WAVENEXT["wave_next\nper sample\ncnt >= G_WpC"]
        ROM3["ROM Pipeline\nRegisters"]
    end

    subgraph S4 ["Stage 4"]
        direction TB
        MUX8["8 × Waveform\nMux per sample\ncurr vs next"]
    end

    subgraph S5 ["Stage 5"]
        direction TB
        FINAL["Final Mux\naxis_fc_s_curr\n8:1 select"] --> SKID["axis_register\nSkid Buffer"]
        SKID --> OUT["axis_fc_data\n256 bits"]
    end

    S1 --> S2 --> S3 --> S4 --> S5
```

### Wave Counting & Chip Transition Detail

```mermaid
stateDiagram-v2
    [*] --> Counting : arm asserted
    Counting --> Counting : wave_count + new_waves < G_WpC
    Counting --> ChipTransition : wave_count + new_waves >= G_WpC
    ChipTransition --> Counting : latch next symbol as current\nreset counter to remainder

    state Counting {
        [*] --> DetectMSB : each axis_fc_clk
        DetectMSB --> AccumWaves : count MSB 1→0 transitions\nacross 16 samples
        AccumWaves --> UpdateCounter : add to running total
    }

    state ChipTransition {
        [*] --> AssertWaveNext : per-sample wave_next
        AssertWaveNext --> MuxNextWaveform : affected samples\nuse next symbol LUT
    }
```

## Directory Structure

```
dds/
├── doc/
│   ├── non_commensurate_sample_ram_generator.py   # Generates dds_hdl_pkg.sv and 8 LUT .vh files
│   ├── validate_waves.py                       # Post-simulation waveform validation
│   └── check_lut.py                            # LUT integrity checker
├── hdl/
│   ├── dds.sv                                 # Top-level module
│   ├── dds_hdl_pkg.sv                          # Auto-generated constants package
│   ├── phase_accumulator.sv                    # 16-parallel 48-bit phase accumulators
│   ├── symbol_interface.sv                     # CDC + symbol-to-waveform-code mapping
│   └── wave_mux.sv                             # LUT ROM, wave counting, JESD muxing
├── hvl/
│   ├── dds_tb.sv                              # GPS-vector testbench (external vectors required)
│   ├── dds_packet_tb.sv                       # Symbol-mode samples and start-of-packet check
│   ├── dds_smoke_tb.sv                        # Bounded tone-mode integration smoke test
│   └── wave_mux_tb.sv                         # Standalone waveform-table/mux checks
├── inc/
│   ├── dds_filelist.mk                         # Makefile filelist fragment
│   ├── psin.vh                                # +sin LUT (4096 x 16-bit hex)
│   ├── nsin.vh                                # -sin LUT
│   ├── pcos.vh                                # +cos LUT
│   ├── ncos.vh                                # -cos LUT
│   ├── psin_pcos.vh                           # +sin+cos LUT
│   ├── psin_ncos.vh                           # +sin-cos LUT
│   ├── nsin_pcos.vh                           # -sin+cos LUT
│   └── nsin_ncos.vh                           # -sin-cos LUT
├── Makefile                                   # Build and simulation orchestration
└── README.md                                  # This file
```

## Build & Simulation

### Prerequisites

- Aldec Riviera-PRO or Active-HDL (primary simulator)
- Xilinx Vivado (alternate flow)
- Python 3.x with NumPy and Matplotlib (for LUT generation and validation)

### Regenerate LUT Files and Package

```bash
cd doc/
python3 non_commensurate_sample_ram_generator.py
```

This regenerates:
- `hdl/dds_hdl_pkg.sv` — all computed `localparam` constants
- `inc/*.vh` — all eight 4096-entry waveform lookup tables

### Run Simulation

```bash
make generate        # Full build + simulation with log capture
make validate_tones  # Post-sim waveform validation (generates .png plots)
make verilator_all   # Bounded tone-mode DDS integration smoke test
make verilator_dds_packet # Symbol mode: every symbol once and in order, start-of-packet marker
make verilator_wave_mux_check # Standalone waveform selection and LUT check
make clean           # Remove build artifacts
```

The legacy GPS-vector testbench requires external `Vectors/LongVectors/L1.prn01.i.out`
and `L1.prn01.q.out` files; the Verilator smoke target does not depend on them.

### Simulation Defines

| Define | Description |
|---|---|
| `TONE_TEST` | Run test-tone mode (cycles through all 8 tone/waveform configurations) |
| `GPS_TEST` | Run GPS modulated mode with P-code and C/A-code symbol streams |
| `LENGTH` | Number of simulation iterations (default: 4096) |

## Design Considerations

1. **Non-commensurate rate**: At 6 GS/s and 1.5754 GHz carrier, each wave spans ~3.81 samples. The 48-bit accumulator provides sub-PPB frequency accuracy ($\frac{1}{2^{48}} \approx 3.6 \times 10^{-15}$ phase resolution per step).

2. **Chip transition alignment**: Because 154 waves/chip does not divide evenly into 16-sample frames, the chip boundary can occur at any sample position within a frame. The wave counter dynamically tracks this, and the waveform mux operates per-sample to handle split-chip frames.

3. **Timing closure at 375 MHz**: The pipeline is designed with multiple register stages between ROM reads and the final output mux. All 8 waveforms are looked up in parallel and pipelined through 5 stages, so the critical path is the final mux select — not the LUT read.

4. **BPSK vs QPSK**: When only I is enabled (`axis_sym_i_ena=1, axis_sym_q_ena=0`), the output is a BPSK tone (+SIN/-SIN). When both are enabled, the output is a QPSK GPS waveform using the pre-computed combined waveforms to avoid runtime addition.
