# display_port

**Unit path:** `iadtm_ip/units/display/display_port`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral DisplayPort link prototype with HPD synchronization, a simplified
training-state sequence, standard 8b/10b symbol generation with per-lane running
disparity, lane mapping, and an AUX-channel idle stub. It is not a compliant
DisplayPort transmitter (no scrambling, exact TPS2/TPS3 sequences, or physical serializer).

**Maturity:** **Behavioral**

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/display_port.sv` | `display_port` | Behavioral prototype | Simplified link-training model; four lane encoders with per-lane running disparity |
| `hdl/dp_8b10b_encoder.sv` | `dp_8b10b_encoder` | Complete, synthesizable | Combinational Widmer-Franaszek 8b/10b encoder (D0.0-D31.7 and the 12 K characters) |

### 8b/10b encoder

`dp_8b10b_encoder` encodes one byte (`i_data` = `{HGF, EDCBA}`, so K28.5 is `8'hBC`) with the
running disparity on `i_rd` (0 = RD-, 1 = RD+). `o_sym` is `{j,h,g,f,i,e,d,c,b,a}`, so bit 0
is `a`, the first bit transmitted; `o_rd` is the disparity after the symbol. `i_k` selects the
control alphabet (K28.0-K28.7, K23.7, K27.7, K29.7, K30.7); any other `i_k` byte raises `o_k_err`.

In `display_port`, each lane has its own encoder and running disparity. Characters per state:

| Link state | Character on every lane |
|------------|-------------------------|
| Idle, TPS2 (simplified), link ready | K28.5 |
| Clock recovery (TPS1) | D10.2 |
| Video, `de` high | R on lane 0, G on lane 1, B on lane 2, D0.0 on lane 3 |
| Video, `de` low | K27.7 (BE) while `hsync` or `vsync` is high, otherwise K28.5 (BS) |

After reset each lane holds K28.5 (RD-) as the last symbol sent, so the first encoded symbol
starts at RD+.

---

## HVL Files

| File | Status |
|------|--------|
| `hvl/display_port_hvl_pkg.sv` | Skeleton package |
| `hvl/display_port_tb.sv` | Self-checking testbench (118 checks, see Verification) |

---

## Verification

Run with `make verilator_all` from this directory.

| Part | Checks |
|------|--------|
| A. Code-table vectors | 30 code-table symbols (K28.0/1/5/7, K23.7, K27.7, K29.7, K30.7, D0.0, D3.1, D5.6, D7.0, D10.2, D11.6, D11.7, D14.7, D17.7, D21.5, D30.3, D31.7) with the resulting disparity, for both RD columns where they differ |
| B. Exhaustive | All 256 bytes x K x RD: legal symbol disparity (0, or the polarity that returns RD), exact `o_rd`, run length <= 5, `o_k_err` exact, no two characters share a symbol |
| C. Random stream | 20000 characters (12% K): bit-stream disparity stays in {0, +2}, run length <= 5 across symbol boundaries, round-trip decode, commas only at the start of K28.1/5/7 (plus the known overlapping comma of K28.7), every K28.1/5/7 starts a comma |
| D. `display_port` | Reset symbol, 8-clock HPD filter, training with the 20-bit timers forced to their terminal count, then every lane symbol on every clock is decoded, compared with the expected character for TPS1, idle, blanking (BS/BE) and video, and checked for bounded disparity and agreement with the tracked `rd` |

Mutation checks (14 encoder and `display_port` mutants, plus the previous approximate
encoder) are all caught by the bench.

---

## Current Interface

A DisplayPort (DP) link-layer or physical-layer controller producing the differential
signal pairs required by the DisplayPort standard. Expected interface:

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | System/pixel clock |
| `rst_n` | input | Active-low reset |
| `pixel_data[23:0]` | input | RGB pixel data |
| `hsync`, `vsync` | input | Sync signals |
| `dp_lane_p/n[3:0]` | output | DisplayPort differential lanes |
| `dp_aux_p/n` | inout | AUX channel |
| `dp_hpd` | input | Hot-plug detect |

---

## Known Issues / TODO

- Add DisplayPort scrambling (LFSR, 16-bit) and the exact TPS2/TPS3 sequences; link training
  currently sends K28.5 for TPS2.
- Implement AUX transactions, DPCD capability exchange, and sink-driven training feedback.
- Replace pseudo-serial lane outputs with a physical transceiver interface.
- Implement `display_port_hvl_pkg.sv` (the testbench is self-contained).
- Scope: decide whether to target DP 1.1/1.2/2.0 and whether to implement the link training state machine.
