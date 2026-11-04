# display_port

**Unit path:** `iadtm_ip/units/display/display_port`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral DisplayPort link prototype with HPD synchronization, an AUX channel
transaction engine, DPCD capability exchange, sink-driven link training (clock recovery and
channel equalisation, with swing / pre-emphasis feedback and rate fallback), standard 8b/10b
symbol generation with per-lane running disparity, and lane mapping. It is not a compliant
DisplayPort transmitter (no scrambling, exact TPS2/TPS3 sequences, or physical serializer).

**Maturity:** **Behavioral**

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/display_port.sv` | `display_port` | Behavioral prototype | Top: HPD filter, trainer and AUX engine, four lane encoders with per-lane running disparity |
| `hdl/dp_aux_ctrl.sv` | `dp_aux_ctrl` | Behavioral, synthesizable | One AUX request, one reply: native AUX and I2C-over-AUX, DEFER / timeout retries |
| `hdl/dp_link_trainer.sv` | `dp_link_trainer` | Behavioral, synthesizable | DPCD capability read, clock recovery, equalisation, rate fallback |
| `hdl/dp_8b10b_encoder.sv` | `dp_8b10b_encoder` | Complete, synthesizable | Combinational Widmer-Franaszek 8b/10b encoder (D0.0-D31.7 and the 12 K characters) |

### AUX channel

`dp_aux_ctrl` takes one request (`i_req_cmd`, `i_req_addr`, `i_req_len` 0-16, `i_req_wdata`),
sends it, decodes the reply and pulses `o_done` with `o_status`:

| `o_status` | Meaning |
|------------|---------|
| 0 | ACK |
| 1 | NACK (final, never retried) |
| 2 | DEFER still returned after `DEFER_RETRIES` re-sends |
| 3 | No reply, after `TIMEOUT_RETRIES` re-sends |
| 4 | Malformed reply, after `TIMEOUT_RETRIES` re-sends |

Commands: 8 / 9 native write / read; 0 / 1 / 4 / 5 I2C-over-AUX write / read, with and without
MOT. A DEFER is re-sent after `DEFER_WAIT_US`; no reply in `REPLY_TO_US` (400 us) re-sends at
once. The line must be idle for 2 half-bits before the next request.

**Line coding is this unit's own definition and has not been checked against a VESA
reference sink** (the specification was not available when it was written). The pair is a
digital model: `p != n` is a valid signal with level `p`, `p == n` is idle. One unit
interval is 1 us (two half-bits). A frame is 16 SYNC bits (all 0), a START violation (low
4 half-bits, high 4), the bytes MSB first, and STOP (high 4 half-bits, then released); 1 is
sent high-low, 0 low-high. Request bytes are `{CMD, ADDR[19:16]}`, `ADDR[15:8]`, `ADDR[7:0]`,
`LEN-1` (absent for an address-only request) and the write data; the reply is
`{I2C reply[1:0], native reply[1:0], 4'b0}` and the read data. The receiver measures the bit
period on the SYNC edges and tolerates a sink bit period about 20 % off nominal.

### Link training

On a stable HPD (8-clock filter), `dp_link_trainer` runs:

1. `SET_POWER` = D0 (0x600).
2. Read the 15 capability bytes (0x000-0x00E): rate, lane count, TPS3 support,
   `TRAINING_AUX_RD_INTERVAL`. The rate is the highest of RBR / HBR / HBR2 that `LINK_BW`
   and the sink allow; the lane count the lower of `NLANES` and the sink's (1, 2 or 4).
3. Write `LINK_BW_SET` and `LANE_COUNT_SET`.
4. Clock recovery: TPS1 and the lane settings (0x102-), wait (100 us, or the read interval
   x 4 ms), read the status (0x202-0x207). Follow the sink's swing and pre-emphasis requests;
   give up after `CR_SAME_MAX` tries at one swing, `CR_LOOP_MAX` in all, or at `MAX_SWING`.
5. Equalisation: TPS2 (TPS3 at HBR2 if the sink supports it), wait (400 us), read the
   status; done when every lane has `CR_DONE`, `CHANNEL_EQ_DONE`, `SYMBOL_LOCKED` and
   `INTERLANE_ALIGN_DONE` is set. At most `EQ_LOOP_MAX` reads.
6. Write `TRAINING_PATTERN_SET` = 0x20 (training off) and send video.

A failed attempt steps the rate down (HBR2, HBR, RBR) and starts again at step 3; failing at
RBR sets `link_fail`. An AUX failure fails the training at once. `link_fail_code`: 1 AUX,
2 sink capabilities, 3 clock recovery, 4 equalisation. `link_up` or `link_fail` holds until
HPD drops, and a dropped HPD aborts training.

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
| `hvl/display_port_hvl_pkg.sv` | Shared package: scoreboard class, 8b/10b symbol helpers and constants, DPCD addresses (compiled first; imported by both benches and the sink model) |
| `hvl/dp_aux_sink_model.sv` | Behavioral DisplayPort sink: AUX frame decoder / replier, DPCD and EDID, lane status and adjust requests, fault knobs, request log, main-link pattern detection |
| `hvl/dp_aux_ctrl_tb.sv` | Self-checking bench for `dp_aux_ctrl` (78 checks, top `dp_aux_ctrl_tb`) |
| `hvl/display_port_tb.sv` | Self-checking bench for the encoder and `display_port` (222 checks, top `display_port_tb`) |

---

## Verification

Run with `make verilator_all` from this directory (Verilator 5 with `--timing`; both tops
must report `PASS`).

| Part | Checks |
|------|--------|
| A. Code-table vectors | 30 code-table symbols (K28.0/1/5/7, K23.7, K27.7, K29.7, K30.7, D0.0, D3.1, D5.6, D7.0, D10.2, D11.6, D11.7, D14.7, D17.7, D21.5, D30.3, D31.7) with the resulting disparity, for both RD columns where they differ |
| B. Exhaustive | All 256 bytes x K x RD: legal symbol disparity (0, or the polarity that returns RD), exact `o_rd`, run length <= 5, `o_k_err` exact, no two characters share a symbol |
| C. Random stream | 20000 characters (12% K): bit-stream disparity stays in {0, +2}, run length <= 5 across symbol boundaries, round-trip decode, commas only at the start of K28.1/5/7 (plus the known overlapping comma of K28.7), every K28.1/5/7 starts a comma |
| D. `display_port` | Reset symbol, 8-clock HPD filter, then link training against the sink model with every lane symbol on every clock decoded and compared with the expected character, and checked for bounded disparity and agreement with the tracked `rd` |

`dp_aux_ctrl_tb`: T1 native write (frame on the wire: 16 SYNC edges, 1 us bit period, START
timing, duration), T2 native read, T3 16-byte write and read back, T4 I2C-over-AUX including MOT
reads through the EDID and an absent device, T5 NACK is final, T6 DEFER retries and the 50 us
wait, T7 no reply (400 us timeout, retries), T8 malformed replies (cut short, early SYNC edge),
T9 sink bit period +-20 % and a reply 350 us late, T10 back-to-back requests with 1 us idle
after each reply.

`display_port_tb` part D scenarios: A clean HBR2 training (exact DPCD request sequence,
TPS1 to status 245.1 us, TPS3 to status 545.0 us), B per-lane swing and pre-emphasis requests,
C-D fallback HBR2 to HBR to RBR, E equalisation fallback, F / G no rate locks / equalises
(fail codes 3 / 4), H AUX faults (no reply, NACK, DEFER) and unusable capabilities (fail
code 2), I sink capabilities (lane count, rate limit, no TPS3, read interval), J no lane
alignment, K / L swing requests that repeat or never settle (retry limits).

Mutation checks: 35 mutants of `dp_aux_ctrl`, `dp_link_trainer` and `display_port` (pattern
and DPCD writes, adjust handling, retry limits, timer values, bit order, START / STOP / SYNC
lengths, receiver windows, reply decode, HPD abort, lane / rate selection, `link_state`
mapping) are all caught by one bench or the other, as were 14 encoder and `display_port`
mutants and the previous approximate encoder.

---

## Current Interface

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | System clock (`CLK_KHZ`, at least 8 MHz) |
| `rst_n` | input | Active-low reset |
| `pixel_data[23:0]` | input | RGB pixel data |
| `hsync`, `vsync`, `de` | input | Sync and data enable |
| `link_lane_0..3_p/n` | output | DisplayPort differential lanes |
| `aux_ch_p/n` | inout | AUX channel (digital model, see AUX channel) |
| `hpd` | input | Hot-plug detect |
| `link_up`, `link_fail`, `link_fail_code[2:0]` | output | Training result |
| `link_rate[7:0]`, `link_lanes[2:0]` | output | Trained rate (`LINK_BW_SET` code) and lane count |
| `lane_swing[7:0]`, `lane_preemph[7:0]` | output | Trained levels, 2 bits per lane |

Parameters: `CLK_KHZ` (100000), `NLANES` (4), `LINK_BW` (2 = HBR; 3 enables HBR2), and the
unused `PIXEL_CLK_KHZ`, `H_ACTIVE`, `V_ACTIVE`.

---

## Known Issues / TODO

- Add DisplayPort scrambling (LFSR, 16-bit) and the exact TPS2/TPS3 sequences; link training
  currently sends K28.5 for TPS2 and scrambling stays disabled.
- The AUX line coding is this unit's own and has not been checked against a VESA reference
  sink; the sink model is the only counterpart it has been run against.
- Replace pseudo-serial lane outputs with a physical transceiver interface.
- Scope: decide whether to target DP 1.1/1.2/2.0.

---

## Revision History

| Date | Change |
|------|--------|
| 2026-10-31 | FEAT-017: added `dp_aux_ctrl` (AUX transactions), `dp_link_trainer` (DPCD exchange and sink-driven clock recovery / equalisation with rate fallback), the sink model and `dp_aux_ctrl_tb`; `display_port` gained `CLK_KHZ` and the link-status ports |
