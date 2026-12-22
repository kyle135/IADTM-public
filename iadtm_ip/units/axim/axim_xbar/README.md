# axim_xbar

**Unit path:** `iadtm_ip/units/axim/axim_xbar`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md) (`FEAT-046`).

## Overview

An AXI4 N-master x M-slave crossbar (`axim_xbar`) and an AXI4 slave for an external
**synchronous** SRAM with byte-write enables (`axim_sync_sram`). Byte writes drive the
SRAM's `BW_n` pins straight from `WSTRB`: a partial, narrow or unaligned write is one
SRAM cycle, with no read-modify-write.

`iadtm_asic/IADTM_1000/hdl/asic_top.sv` uses `axim_xbar` (`FEAT-046`, 2026-12-22) with one
master, the CPU's data bus through `ahb_to_axim`, and two slaves, `axim_sram` and
`axim_uart`, each behind an [`axim_to_axil`](../axim_to_axil/README.md) bridge. The ASIC's
SRAM is asynchronous and 16 bits wide, so `axim_sram`, not `axim_sync_sram`, drives it.

**Maturity:** **Simulation Verified** (self-checking random regression and mutation
check under Verilator 5.020, bench also under 5.052; not synthesized; no hardware)

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_xbar.sv` | `axim_xbar` | AXI4 crossbar |
| `hdl/axim_xbar_arb.sv` | `axim_xbar_arb` | Round-robin arbiter with grant lock |
| `hdl/axim_xbar_fifo.sv` | `axim_xbar_fifo` | Small synchronous FIFO |
| `hdl/axim_xbar_decerr.sv` | `axim_xbar_decerr` | Default slave: DECERR for unmapped addresses |
| `hdl/axim_sync_sram.sv` | `axim_sync_sram` | AXI4 slave to synchronous SRAM with `BW_n` |

Ports use `s_*` (master-facing) and `m_*` (slave-facing) AXI names, not the `i_`/`o_`
prefixes of the older `axim_*` units.

---

## Module: `axim_xbar`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `NM` | 2 | Masters |
| `NS` | 2 | Slaves (plus the internal DECERR slave) |
| `IDW` | 4 | Master ID width; the slave-side ID is `IDW + clog2(NM)` bits |
| `AW` / `DW` | 32 / 64 | Address and data width |
| `MAXO` | 4 | Outstanding writes, and separately reads, per master |
| `BASE`, `MASK` | — | Packed `NS*AW` address map: slave `s` is hit when `(addr & MASK[s]) == BASE[s]`; lowest index wins |

- **Decode:** a miss goes to `axim_xbar_decerr` (B = DECERR after WLAST; ARLEN+1 R beats
  of DECERR).
- **Arbitration:** per slave, round-robin on AW and on AR; a presented grant is held
  until accepted, so VALID and payload stay stable.
- **IDs:** slave-side ID = `{master index, master ID}`; B and R route back on the upper bits.
- **Ordering:** a master's outstanding writes (and reads) go to one slave at a time; an
  AW/AR to another slave waits for the earlier responses. Same-ID order holds with no
  per-ID tracking.
- **Write data:** W follows AW order through a per-master target FIFO and a per-slave
  master FIFO; W bursts never interleave at a slave. W before its AW is held.
- **Timing:** decode, arbitration and muxing are combinational (one cycle). No register
  slices yet.

## Module: `axim_sync_sram`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `SAW` | 17 | SRAM word-address width |
| `PL` | 2 | Read latency (1 flow-through, 2 pipelined) |
| `WL` | 0 | Write-data latency (0 with the address, 2 late-write/NoBL) |
| `RFD` | 8 | Read-return FIFO depth; `PL + 2` or more for full read rate |

| Pin | Function |
|-----|----------|
| `sram_ce_n`, `sram_we_n` | One cycle per access |
| `sram_bw_n[NB-1:0]` | Byte-write enables, with the address |
| `sram_addr[SAW-1:0]` | AXI address bits `[SAW+LB-1:LB]` |
| `sram_dq_o`, `sram_dq_oe` | Write data and pad enable, in cycle C(`WL`) |
| `sram_dq_i` | Read data, captured at the end of cycle C(`PL`) |

Byte writes: `BW_n = ~(WSTRB & lane_mask)`, where `lane_mask` is the set of lanes legal
for the beat's address and size (AXI A3.4.1), so stray strobes never write. A beat whose
effective strobe is zero is accepted with no SRAM cycle. FIXED, INCR (to 256 beats) and
WRAP bursts, narrow sizes and unaligned starts are supported. A direction change waits for
the other pipeline to empty, leaving at least one idle DQ cycle. BRESP is SLVERR when
WLAST is not on beat AWLEN+1 (extra beats are dropped); exclusive accesses get OKAY.
Throughput with 16-beat bursts: 0.89 beats a clock each way (about 2 clocks per burst).

---

## Verification

`make verilator_all` runs `axim_xbar_tb`: two random masters, the crossbar, two
`axim_sync_sram` (PL/WL 2/0 and 1/2; the second behind a 4-deep AW queue) and the DECERR
region. Each master checks every read lane against its own byte-exact model of a private
window, plus RID, RRESP, RLAST, BID and BRESP. The SRAM models flag DQ contention, a
missing turnaround cycle, undriven write data and write cycles with every `BW_n` high;
checkers on all ten channels flag VALID dropped or payload changed before READY.
Stimulus includes full, partial, all-zero and out-of-lane strobes, directed byte,
halfword and word writes, unaligned and 256-beat bursts, wrong WLAST, and batches of up
to four bursts across slaves.

| Script (from the unit directory) | Result on 2026-12-18 |
|---|---|
| `make verilator_all` | PASS |
| `scripts/regress.sh` (PL0 WL0 PL1 WL1 = 2012, 1022, 2110, 3221; seeds 1-5; 400 ops per master) | 20/20 PASS |
| `scripts/mutate.sh` (13 injected RTL bugs) | 13/13 caught |
| `scripts/run.sh SEED NOPS PL0 WL0 PL1 WL1` | one run with chosen timing; `+perf +perf_slv=N` on the binary measures throughput |

`NM` = 1 with 32-bit data runs in the ASIC's `make sim-axi` (2026-12-22), single beats only.

Not done: synthesis, gate-level simulation, formal AXI checks, `NM`/`NS` above 2 (lint
only), vendor SRAM models.

## Known Issues / TODO

- No register slices for timing closure.
- One slave at a time per master: a master streaming to two slaves at once waits at each
  switch.
- `axim_sync_sram` runs one burst at a time; B is not overlapped with the next AW.
- `BW_n` is assumed sampled with the address; confirm against the chosen part.
- No QoS, REGION, CACHE or USER signals; no exclusive-access monitor.

## Revision History

| Date       | Commit    | Change |
|------------|-----------|--------|
| 2026-12-22 | `fee82453` | `axim_xbar_arb` used its `IW` before declaring it, which slang (and so the synthesis flow) rejects; `IW` is now a derived parameter. No change in behaviour; the bench passes in Verilator 5.052. Used in `asic_top` (`FEAT-046`). |
| 2026-12-18 | `2c840034` | New unit (`FEAT-046`): `axim_xbar`, `axim_sync_sram`, their bench and the regression and mutation scripts. |
