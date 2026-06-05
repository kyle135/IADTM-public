# I/O Daughterboard — Board Planning Spec

**Project:** Custom MIPS-I (32-bit) Linux machine on the EP4CGX150 GX core board
**Board:** Rigid stacked I/O daughterboard on the core board's J4/J5 (HDR_32×2) headers
**Status:** Pinout assigned (pre-schematic). J4/J5 map extracted & verified; `fpga_top.qsf` filled.
**Date:** 2026-06-04
**Core board:** QMTECH EP4CGX150DF27 (github.com/ChinaQMTECH/EP4CGX150DF27_CORE_BOARD) — schematic + vendor QSF are the authoritative pin source.
**Related files:** `fpga_top.sv`, `fpga_top.qsf` (assigned), `sdram_256m16_controller.sv`, `j4j5_pinout.md` (verified connector map)

---

## 1. System context

| Element | Where | Notes |
|---|---|---|
| FPGA | core board | EP4CGX150DF27I7 (Cyclone IV GX, 672-FBGA, ind, −7) |
| Clock | core board | 50 MHz osc (Y1, B14); CPU/SDRAM run at 25 MHz (÷2) until a PLL is added |
| Main RAM | core board | 256 Mbit SDR SDRAM = **32 MB** (bank 6) |
| Config | core board | EPCS / Active-Serial; JTAG header |
| Expansion | **J4 / J5** | two HDR_32×2 (128 pins) — the entire interface to this board |
| CPU | RTL | fully-compliant MIPS-I 32-bit (R3000-class, TLB/MMU) |
| OS target | — | **Linux (MMU)**; rootfs on microSD |

The core board is FPGA + clock + SDRAM only. Every peripheral and the fast-RAM tier
live on this daughterboard, reached solely through J4/J5.

---

## 2. Memory hierarchy & physical map

Contiguous RAM from `0x0` so Linux sees a single bank (no discontiguous-memory config).

```
0x0000_0000 – 0x01FF_FFFF   SDR SDRAM   (32 MB, core board)   kernel + low mem
0x0200_0000 – 0x05FF_FFFF   HyperRAM    (64 MB, this board)   contiguous main RAM
0x1000_0000 – 0x1000_01FF   peripheral window (APB, 8 slots)
0x1FC0_0000 – ...           boot ROM (block RAM)
```
Cacheable via kseg0 (`0x8000_0000`); uncached alias kseg1 (`0xA000_0000`) for the
classic R3000 coherence path (MIPS-I has no `CACHE` instruction).

| Tier | Capacity | BW (target) | Latency |
|---|---|---|---|
| Block RAM (M9K) — boot ROM, L1 cache, TCM | ~810 KB | single-cycle | — |
| HyperRAM (fast, this board) | 64 MB | ~400–660 MB/s | cached burst |
| SDR SDRAM (core board) | 32 MB | ~50–166 MB/s | cached |
| microSD (disk, this board) | — | ~12–25 MB/s | block |

**Total main memory: ~96 MB** — comfortable for a minimal MMU Linux.

---

## 3. Peripheral set

### 3.1 HyperRAM fast RAM  *(the critical block)*
- **Config:** 4× HyperRAM (x8) in lockstep → **32-bit path**, 64 MB, behind an L1 cache in block RAM.
- **Part class:** 3.0 V HyperRAM family (VCC/VCCQ 2.7–3.6 V) → **native on a 3.3 V bank, no level shifters**.
  - **>>VERIFY<< die density/voltage:** 3.0 V parts commonly top out at 128 Mbit / 16 MB (32 MB dies are mostly 1.8 V). 4× 16 MB = 64 MB is the clean ceiling. 128 MB needs 1.8 V (impractical fast bidir shifting) or 8-device multi-drop — not recommended.
- **Pins (~39):** `DQ[31:0]` (32) + per-lane `RWDS` (4) + shared `CK`/`CS#`/`RESET#` (3). One 3.3 V bank, contiguous.
- **Clock:** derated **50–83 MHz DDR** over headers (full 166 MHz is respin-only).
- **Controller:** `hyperram_x4_ctrl` — lockstep CA broadcast to all 4 lanes, **per-lane read deskew** (4 source-synchronous capture domains recombined), burst = cache line.
- **Why it survives headers:** each lane keeps its own `RWDS`, so reads are per-lane source-synchronous (header flight delay is common-mode). This is the distinction from parallel DDR, which is *not* header-viable.

### 3.2 VGA — 12-bit resistor ladder
- 4 bits/channel R/G/B (4096 colors) + HS/VS. Weighted ladder per channel into 75 Ω; **resistor values sized for 3.3 V drive** (all header banks are 3.3 V — settled, see §5).
- Analog output → indifferent to header SI. Connector: DE-15. Assigned to CONN A pins 5–18.
- **Pins: 14.**

### 3.3 PS/2 keyboard + mouse
- Two Mini-DIN-6 ports, **5 V**, bidirectional CLK/DATA (mouse needs host→device).
- **BSS138 + pull-ups** per line (discrete, not auto-direction shifters — those fight PS/2's strong pull-ups). Low side on a 3.3 V bank.
- Needs a 2nd PS/2 controller IP instance (mouse).
- **Pins: 4.**

### 3.4 UART
- 3.3 V to FPGA. MAX3232 + DE-9 (period-correct) or USB-UART bridge — either presents TX/RX.
- **Pins: 2** (+2 if RTS/CTS).

### 3.5 LEDs / buttons
- SoC has `leds[3:0]` + `ckey[3:0]`. `leds[1:0]` use the core board's on-board LEDs; `rst_n` uses core KEY0.
- This board: `leds[3:2]` + `ckey[3:0]`.
- **Pins: 6.**

### 3.6 SPI-NOR flash (BIOS)
- W25Q-class, QSPI-capable. 3.3 V bank. ≤50 MHz trivial over headers.
- **Pins: 6** (`cs`, `clk`, `io[3:0]`).

### 3.7 microSD (disk)
- Push-push socket, 4-bit SD mode (~12–25 MB/s @ 25–50 MHz). 3.3 V bank.
- **Pins: 7** (`clk`, `cmd`, `dat[3:0]`, `cd`).

### 3.8 Provisioned (footprints; low-speed)
- 7-seg (4 dig + 8 seg), HD44780 LCD (rw/rs/en + 8 data), buzzer, IR receiver.
- **Pin-budget resolution (see §4):** drive 7-seg + LCD via an **I²C I/O expander** (PCF8574 / MCP23017) on the existing I²C bus → ~0 extra FPGA pins instead of 23. Buzzer + IR stay direct (2 pins).

---

## 4. Pin budget vs J4/J5

J4/J5 = two HDR_32×2 (128 pins). Per the verified map, each carries **54 user I/O** (pins 1–4 = 3V3, 59–62 = GND, 63–64 = VIN) → **108 usable single-ended I/O total**, all 3.3 V.

| Interface | Direct FPGA pins |
|---|---:|
| HyperRAM (4-wide) | 39 |
| VGA (12-bit) | 14 |
| PS/2 ×2 | 4 |
| UART | 2 |
| LEDs[3:2] + buttons[3:0] | 6 |
| SPI-NOR | 6 |
| microSD | 7 |
| I²C bus 0 / bus 1 | 4 |
| Buzzer + IR | 2 |
| 7-seg + LCD (**via I²C expander**) | 0 |
| **Total** | **~84** |

**~84 used of 108 → ~24 spare** (CONN A pins 50–58, CONN B pins 44–58). The 39-pin HyperRAM is what keeps it from being trivial — driving 7-seg + LCD *directly* (23 pins) would crowd it; the I²C-expander route keeps those off the headers and is fine for slow displays.

**Assignment (in `fpga_top.qsf`):** HyperRAM → CONN B (J5) pins 5–43; all peripherals → CONN A (J4) pins 5–49. So HyperRAM's 39 pins sit entirely on one connector/bank-pair — the contiguous placement its SI wants.

---

## 5. Bank / VCCIO grouping — RESOLVED

**All FPGA VCCIO banks on this core board are 3.3 V** (QMTECH user manual: *"all the FPGA banks IO power level is 3.3V because bank power supply is 3.3V"*). The earlier "2.5/3.3 V mix" worry is **gone** — every header pin is 3.3 V, so there are no voltage-grouping constraints and no level-shifting between FPGA and any 3.3 V part.

Connector → bank mapping (from `j4j5_pinout.md`):

| Connector | Silk | FPGA banks | Balls | User I/O |
|---|---|---|---|---|
| CONN A | J4 | 7 & 8 | low-column (A/B/C/D/E) | 54 |
| CONN B | J5 (U5 on sch) | 3 & 4 | high-column (AA–AF) | 54 |

HyperRAM lands entirely on **CONN B (banks 3 & 4)** — the contiguous single-connector placement its SI wants; this is no longer an open question.

---

## 6. Power

Local regulators from **VIN** (raw); treat the header's 3V3 as reference/pull-up only — don't pull board load through header pins from the core board's FPGA-sized 3.3 V.

| Rail | Source | Load | Notes |
|---|---|---|---|
| 3.3 V | buck from VIN | HyperRAM ×4 (peak, sized ~0.5–1 A), SPI-NOR, microSD, UART, level-shifter low sides, LEDs, I²C, logic | dominant rail; good local decoupling |
| 5 V | VIN passthrough (+ polyfuse) or buck | PS/2 ×2 (~150–200 mA) | per-port polyfuse + bulk cap |
| 3.3 V (alt) | LDO from 5 V | — | option if isolating logic from the buck |

- HyperRAM ×4 switching at speed: per-die **0.1 µF** + shared bulk; size the 3.3 V rail with margin.
- Add bulk input decoupling at the VIN entry.
- **>>VERIFY<<:** VIN is actually on the header and what current the path can carry.

---

## 7. Mechanical (rigid stacked)

- Geometry locked by J4/J5: **>>VERIFY<< pitch (likely 2.54 mm)**, opposite gender, and the **exact spacing + orientation** between J4 and J5 — measure off the board or it won't seat.
- One rigid connector + one with slight compliance to absorb tolerance; **standoffs** to take strain off pins; **pin-1 keying**.
- **HyperRAM placement:** the 4 dies tight, symmetric, and **as close to the J4/J5 crossing as possible** — minimize the uncontrolled header stub on the 32 DDR lines; keep lane lengths matched.

---

## 8. Signal integrity

- **HyperRAM** is the only critical net class. Derate to 50–83 MHz DDR; **length-match `CK`** to all 4 dies; series R on `CK`/`CS#`/`DQ`; short header crossing; per-lane `RWDS` deskew in the controller. **Return-path caveat:** CONN B grounds only pins 59–62, so the header crossing has limited dedicated returns for the 32 DDR lines — carry a solid ground plane right up to the J5 crossing and keep the daughterboard traces short/controlled. The connector crossing is the one uncontrolled discontinuity to manage.
- **microSD** (4-bit, ≤50 MHz), **SPI-NOR** (≤50–100 MHz): moderate, header-fine.
- **VGA:** analog out of the ladder — header-indifferent; just keep the DAC summing node clean.
- **PS/2:** 5 V open-drain, slow — non-issue.

---

## 9. Downstream RTL / QSF implications

New / changed vs the rzrd bring-up SoC:
- `hyperram_x4_ctrl` + L1 cache (block RAM); memory-map decode for `0x0200_0000–0x05FF_FFFF`.
- 12-bit VGA peripheral (widen from 3-bit).
- 2nd PS/2 controller (mouse); bidirectional PS/2 I/O.
- `apb_spi_nor` (BIOS) + `apb_sdcard` (disk) APB slots (6, 7 in the window).
- I²C-expander driver for 7-seg + LCD (reuses an I²C bus).
- `fpga_top.qsf`: **all 84 I/O-board pin locations assigned** ✅ (was blocked on the J4/J5 map; map now extracted). `hr_*` ports added to `fpga_top.sv` with an inert tie-off pending the controller.

---

## 10. Open / blocking items

| # | Item | Blocks |
|---|---|---|
| 1 | 3.0 V 16 MB HyperRAM die sourcing (e.g. ISSI IS66WVH16M8, 2.7–3.6 V) | fast-RAM capacity/voltage |
| 2 | VIN presence + current capability on header | power tree |
| 3 | J4/J5 mechanical (pitch, spacing, gender, J4↔J5 spacing) | board outline / mating |
| 4 | EPCS density (config device) — set in QSF | AS boot / BIOS-in-EPCS option |

**Resolved** (no longer blocking): J4/J5 ball↔pin↔bank map (extracted → `j4j5_pinout.md`); bank VCCIO (all 3.3 V); SDRAM BA0/BA1 (J25/J26) and clock ball (**E22**, was wrongly J20) — both confirmed against the QMTECH vendor QSF.
