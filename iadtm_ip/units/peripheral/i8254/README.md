# i8254

**Unit path:** `iadtm_ip/units/peripheral/i8254`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Intel 8254 programmable interval timer: three 16-bit counters with all six modes, binary
and BCD counting, the count latch and the read-back command. Written for the SGI IRIS
4D/70's IP4 board (`FEAT-088`). **Simulation only:** it has not run on a board. The SGI PROM's
timer test passes on it in simulation.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Port Map](#3-port-map)
4. [Register Map](#4-register-map)
5. [Protocol Behavior](#5-protocol-behavior)
6. [Verification](#6-verification)
7. [Synthesis Results](#7-synthesis-results)
8. [Known Issues / TODO](#8-known-issues--todo)
9. [Revision History](#9-revision-history)

---

## 1. Overview

Everything runs on `i_clk`. A counter's CLK pin is a clock enable, `i_clk_en`: one pulse
for each falling edge of the pin, which is where the 8254 counts. To cascade counters,
pulse the next one's enable when the first one's `o_out` falls.

## 2. HDL Files

| File | Module | Role |
| --- | --- | --- |
| `hdl/i8254.sv` | `i8254` | Top: register decode, latch and read-back commands |
| `hdl/i8254_counter.sv` | `i8254_counter` | One counter |

## 3. Port Map

| Port | Direction | Width | Description |
| --- | --- | --- | --- |
| `i_clk` | in | 1 | System clock |
| `i_rst_n` | in | 1 | Active-low synchronous reset |
| `i_wr` | in | 1 | Write strobe, one clock an access |
| `i_rd` | in | 1 | Read strobe, one clock an access |
| `i_adr` | in | 2 | Register |
| `i_wdat` | in | 8 | Write data |
| `o_rdat` | out | 8 | Read data, combinational from `i_adr`; take it with `i_rd` |
| `i_clk_en` | in | 3 | CLK 0-2, one pulse per falling edge |
| `i_gate` | in | 3 | GATE 0-2, synchronous to `i_clk` |
| `o_out` | out | 3 | OUT 0-2 |

Hold `i_wr` or `i_rd` for one clock only: each clock is an access, and a read moves the
byte pointer.

## 4. Register Map

| `i_adr` | Write | Read |
| --- | --- | --- |
| 0-2 | Counter 0-2 count | Latched status, latched count or running count |
| 3 | Control word, count latch, or read-back command | 0 |

| Control bits | Meaning |
| --- | --- |
| 7:6 | Counter 0-2; 3 is the read-back command |
| 5:4 | 0 latches the count; 1 low byte, 2 high byte, 3 low then high |
| 3:1 | Mode 0-5 (6 and 7 are 2 and 3) |
| 0 | BCD |

A read-back command latches the count of the counters in bits 3:1 when bit 5 is 0, and
their status when bit 4 is 0. The status byte is OUT, null count, then control bits 5:0.

## 5. Protocol Behavior

- A count written goes into the counter on the next CLK, so mode 0 raises OUT N + 1 CLKs
  after the write.
- Modes 2 and 3 take a new count at the end of the current cycle or half cycle, or when
  the gate rises. A low gate forces OUT high at once.
- With two-byte counts, the counter sees the new value only when the high byte is written.
- The 8254 powers up undefined. Here reset gives mode 0, two-byte access, OUT low and
  nothing counting until a count is written.

**SGI 4D/70 (IP4):** counter 2 runs from 3.6864 MHz and its OUT clocks counters 0 and 1.
The PROM values taken from the 4D/340 are `0x400`, `0x3C` and `0x24`, all in mode 2, which
give 3600 Hz, 60 Hz and 100 Hz. The latches that hold interrupts 2 and 4 until the CPU
acknowledges them are board logic, not part of this unit.

## 6. Verification

`make verilator_all` runs `hvl/i8254_tb.sv`. It compares OUT, CLK by CLK, with waveforms
written out from the datasheet: every mode, gates, retriggers, new counts while running,
BCD, byte access, count latch and read-back, then the 4D/70's three-counter chain. 47
checks pass (Verilator 5.055 development build, 2026-12-22; not yet run on the repository's 5.052).

## 7. Synthesis Results

Yosys 0.72 with the slang reader, 2026-12-22; not placed and not timed.

| Target | LUTs | Flip-flops | Other |
| --- | --- | --- | --- |
| Generic 4-input LUTs | 667 | 249 | - |
| Xilinx 7-series | 479 | 249 | 48 CARRY4 |

## 8. Known Issues / TODO

- Built in Quartus only as part of the [SGI 4D/70](../../computer/sgi_iris_4d70/README.md) (25 MHz met); no board run.

## 9. Revision History

| Rev | Date | Commit | Summary |
| --- | --- | --- | --- |
| 1.0 | 2026-12-22 | `776c90e` | Created for the SGI 4D/70 (`FEAT-088`). |
