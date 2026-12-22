# scn2681

**Unit path:** `iadtm_ip/units/peripheral/scn2681`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Signetics SCN2681 dual asynchronous receiver/transmitter (DUART): two serial channels with
their baud rate generator, a 16-bit counter/timer, interrupts, a 7-bit input port and an
8-bit output port. Written for the SGI IRIS 4D/70's IP4 board (`FEAT-088`), whose console
is on one. **Simulation only:** it has not run on a board. The SGI PROM's serial
port tests pass on it in simulation.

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

Everything runs on `i_clk`. The 3.6864 MHz crystal is a clock enable, `i_x1_en`, that
averages 3,686,400 pulses a second and is never high for two clocks in a row; from 25 MHz,
an accumulator that adds 2304 modulo 15625 gives it. `RxD` and the input port pass two
synchronizing flops inside the unit.

The behavior follows the Signetics datasheet:
[SCN2681](https://transputer.net/mtw/imsb016/doc/duart/scn2681.pdf).

## 2. HDL Files

| File | Module | Role |
| --- | --- | --- |
| `hdl/scn2681.sv` | `scn2681` | Top: registers, interrupts, ports, counter/timer |
| `hdl/scn2681_channel.sv` | `scn2681_channel` | One channel: transmitter, receiver, FIFO |
| `hdl/scn2681_clock_select.sv` | `scn2681_clock_select` | Baud clock of one direction |

## 3. Port Map

| Port | Direction | Width | Description |
| --- | --- | --- | --- |
| `i_clk` | in | 1 | System clock |
| `i_rst_n` | in | 1 | Active-low synchronous reset |
| `i_x1_en` | in | 1 | One pulse per 3.6864 MHz crystal cycle |
| `i_wr` | in | 1 | Write strobe, one clock an access |
| `i_rd` | in | 1 | Read strobe, one clock an access |
| `i_adr` | in | 4 | Register, A3-A0 |
| `i_wdat` | in | 8 | Write data |
| `o_rdat` | out | 8 | Read data, combinational from `i_adr`; take it with `i_rd` |
| `o_irq_n` | out | 1 | Interrupt request, active low |
| `i_rxd_a`, `i_rxd_b` | in | 1 | Receive data |
| `o_txd_a`, `o_txd_b` | out | 1 | Transmit data |
| `i_ip` | in | 7 | Input port IP0-IP6 |
| `o_op` | out | 8 | Output port OP0-OP7 |

Hold `i_wr` or `i_rd` for one clock only: each clock is an access, and reads of some
registers have effects.

## 4. Register Map

| `i_adr` | Read | Write |
| --- | --- | --- |
| `0`, `8` | MR1 then MR2, channel A, B | MR1 then MR2 |
| `1`, `9` | Status | Clock select |
| `2`, `A` | Reserved (`0xFF`) | Command |
| `3`, `B` | Received character | Character to send |
| `4` | Input port change; clears the change bits | Auxiliary control |
| `5` | Interrupt status | Interrupt mask |
| `6`, `7` | Counter/timer, high and low byte | Counter/timer preset |
| `C` | Reserved (`0xFF`) | - |
| `D` | Input port, bit 7 high | Output port configuration |
| `E` | Start counter (`0xFF`) | Set output port bits |
| `F` | Stop counter (`0xFF`) | Reset output port bits |

## 5. Protocol Behavior

- All character formats, stop lengths and parity modes, multidrop included; both baud rate
  sets, the counter/timer and the input pins (16x and 1x) as clocks.
- The three-character FIFO is backed by the shift register: a fifth unread character
  overruns, and the fourth is the one lost.
- Local loopback needs no receiver enable, keeps `TxD` high and ignores `RxD`.
- A disabled transmitter finishes what it holds.
- A break gives one zero character with the break and framing error bits set.
- The input port's levels at reset do not count as a change.

Differences from the chip:

- Automatic echo and remote loopback pass `RxD` through instead of reclocking it, so they
  repeat the sender's bit timing.
- The open-drain outputs (OP3-OP7 as status) are driven both ways.
- The baud rate test modes behind addresses 2 and A are not there.

**SGI 4D/70 (IP4):** three of these. DUART 1 channel A is the console. On DUARTs 1 and 2,
IP0 and IP1 are CTS, IP3 and IP2 are DCD, OP0 and OP1 are RTS, OP4 and OP5 are DTR (channels
A and B), and OP3 feeds back to IP5 and IP6 as channel B's clock.

## 6. Verification

`make verilator_all` runs `hvl/scn2681_tb.sv`. The bench has its own serial line model,
timed in nanoseconds, so the unit is not only checked against itself. It covers the
formats, every baud rate, FIFO, overrun, errors, breaks, 256 bytes through local loopback,
echo and remote loopback, CTS and RTS control, multidrop, interrupts, both ports, both
counter/timer modes, the 4D/70's OP3 clock wiring and a console-style polled print. 185
checks pass (Verilator 5.055 development build, 2026-12-22; not yet run on the repository's 5.052).

## 7. Synthesis Results

Yosys 0.72 with the slang reader, 2026-12-22; not placed and not timed.

| Target | LUTs | Flip-flops | Other |
| --- | --- | --- | --- |
| Generic 4-input LUTs | 1,168 | 442 | - |
| Xilinx 7-series | 791 | 442 | 72 CARRY4 |

## 8. Known Issues / TODO

- Built in Quartus only as part of the [SGI 4D/70](../../computer/sgi_iris_4d70/README.md) (25 MHz met); no board run.
- The four baud clocks each have their own divider; one shared generator would be smaller.

## 9. Revision History

| Rev | Date | Commit | Summary |
| --- | --- | --- | --- |
| 1.0 | 2026-12-22 | `776c90e` | Created for the SGI 4D/70 (`FEAT-088`). |
