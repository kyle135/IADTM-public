# axim_to_axil

**Unit path:** `iadtm_ip/units/axim/axim_to_axil`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4 slave to AXI4-Lite master bridge. It lets a slave that takes one beat at a time
(`axim_sram`, `axim_uart`) sit behind [`axim_xbar`](../axim_xbar/README.md), as in
`iadtm_asic/IADTM_1000/hdl/asic_top.sv` (`FEAT-046`).

**Maturity:** **Simulation Verified** (random self-checking bench under Verilator 5.052; not
synthesized; no hardware)

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_to_axil.sv` | `axim_to_axil` | AXI4 to AXI4-Lite bridge |

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `IDW` | 4 | ID width |
| `A` | 32 | Address width |
| `D` | 32 | Data width on both sides: 32 or 64 |

Ports: `i_s_axi_*`/`o_s_axi_*` are the AXI4 slave (no LOCK, CACHE, PROT or QOS),
`o_m_axi_*`/`i_m_axi_*` the AXI4-Lite master.

## Behavior

- **Bursts.** Each beat of a FIXED, INCR or WRAP burst is one AXI4-Lite transfer. One write
  burst and one read burst can be in progress, independent of each other.
- **Addresses** are rounded down to the data width; `WSTRB` says which bytes a write changes.
  `axim_uart` needs this: it decodes the low address bits. A narrow read reads the whole
  word, which matters only for registers with read side effects.
- **Responses.** B carries the first error of the burst's beats, or OKAY. Each R beat carries
  its own response.
- **Wrong WLAST** gives SLVERR. An early WLAST ends the burst; beats past `AWLEN` + 1 are
  taken and dropped.
- **Speed.** At best a write beat takes 2 clocks and a read beat 2, plus the slave's own time.

## Verification

`make verilator_all` runs `axim_to_axil_tb` at D = 32 and 64: 1,500 random write and 1,500
random read bursts each, at the same time, against an AXI4-Lite memory with random delays and
a region that answers SLVERR. Every byte is checked against a model kept from the AXI burst
rules, and monitors check that VALID and payload hold until READY, that addresses are aligned
and that there is one transfer a beat. `+seed=n` and `+nops=n` change the run.

On 2026-12-22 it passed with the default seed and six others, and caught seven planted bugs
(wrap as increment, fixed as increment, lost error, early and late WLAST, unaligned read
address, repeated AW).

## Known Issues / TODO

- No beats overlap, so it suits registers and slow memories, not streaming.
- Not synthesized.

## Revision History

| Date       | Commit    | Change |
|------------|-----------|--------|
| 2026-12-25 | `_pending_` | The next beat's address is found without shifting it down and up again, for a shorter path; Yosys proves the unit unchanged. The bench passes. |
| 2026-12-22 | `fee82453` | New unit (`FEAT-046`). |
