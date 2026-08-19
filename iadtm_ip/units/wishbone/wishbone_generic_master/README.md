# wishbone_generic_master

**Unit path:** `iadtm_ip/units/wishbone/wishbone_generic_master/`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

A parameterised **Wishbone B4 pipelined** master bridged from an
**AXI4-Lite slave** request interface. Surrounding logic issues
transactions over AXI-Lite (AW/W/B and AR/R channels); this module
translates each transaction into a single-outstanding Wishbone B4
pipelined cycle on its south-side master port.

The master auto-retries the cycle on `rty_i` (no retry limit) and maps
`err_i` to AXI `BRESP`/`RRESP` = `SLVERR`. `ack_i` returns `OKAY`.

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width (8, 16, 32, or 64). |
| `A` | 32 | Address bus width. |
| `B` | `D/8` | Byte-select / `wstrb` / `sel_o` width. |

---

## Interfaces

### AXI4-Lite slave (north / request side)

| Channel | Signal | Direction | Notes |
|---------|--------|-----------|-------|
| AW | `s_axi_awvalid`, `s_axi_awready`, `s_axi_awaddr[A-1:0]`, `s_axi_awprot[2:0]` | in/out/in/in | Write address |
| W  | `s_axi_wvalid`, `s_axi_wready`, `s_axi_wdata[D-1:0]`, `s_axi_wstrb[B-1:0]` | in/out/in/in | Write data |
| B  | `s_axi_bvalid`, `s_axi_bready`, `s_axi_bresp[1:0]` | out/in/out | Write response |
| AR | `s_axi_arvalid`, `s_axi_arready`, `s_axi_araddr[A-1:0]`, `s_axi_arprot[2:0]` | in/out/in/in | Read address |
| R  | `s_axi_rvalid`, `s_axi_rready`, `s_axi_rdata[D-1:0]`, `s_axi_rresp[1:0]` | out/in/out/out | Read data + response |

AW and W are accepted independently — the FSM waits until both are
captured before launching a write cycle. Writes take priority over reads
when both AW+W and AR are pending in the same cycle.

### Wishbone B4 pipelined master (south / fabric side)

| Signal | Width | Direction | Notes |
|--------|-------|-----------|-------|
| `clk_i`, `rst_i` | 1 | in | Synchronous reset, active-high |
| `addr_o` | `A` | out | Address |
| `dat_o` | `D` | out | Write data |
| `dat_i` | `D` | in  | Read data |
| `we_o`  | 1 | out | Write-enable (1=write, 0=read) |
| `sel_o` | `B` | out | Byte select. Reads drive all-ones. |
| `stb_o` | 1 | out | Strobe — pulse held until `!stall_i` |
| `cyc_o` | 1 | out | Cycle in progress (REQ + WAIT phases) |
| `lock_o` | 1 | out | Tied 0 (no exclusive access yet) |
| `tga_o` | 3 | out | Address tag, tied 0 |
| `tgc_o` | 3 | out | Cycle tag, tied 0 |
| `ack_i` | 1 | in | Transaction completed normally |
| `err_i` | 1 | in | Transaction completed with error |
| `rty_i` | 1 | in | Slave requests retry |
| `stall_i` | 1 | in | Slave back-pressure on STB |

---

## FSM

```
                 +-------+
                 | IDLE  |<------------------------+
                 +-------+                         |
              AW+W present       AR present        |
                  |               (no AW+W)        |
                  v                                |
              +-------+                            |
       +----->| REQ   |  drives stb_o=1, cyc_o=1   |
       |      +-------+  waits for !stall_i        |
       |          |                                |
       |   stall_i deasserts                       |
       |          |                                |
       |   wb_resp same cycle ----> RSP            |
       |          |                                |
       |          v                                |
       |      +-------+                            |
       |      | WAIT  |  cyc_o=1, stb_o=0          |
       |      +-------+  waits for ack/err/rty     |
       |          |                                |
       | rty_i ---+--> back to REQ (auto-retry)    |
       |          |                                |
       |   ack_i / err_i                           |
       |          v                                |
       |      +-------+                            |
       |      | RSP   |  drives B-valid (writes)   |
       |      +-------+  or R-valid (reads)        |
       |          |                                |
       +----------+--------------------------------+
                       bready/rready accepted
```

States:

| State | `cyc_o` | `stb_o` | Purpose |
|-------|---------|---------|---------|
| `S_IDLE` | 0 | 0 | Accepting AXI-Lite AW/W or AR |
| `S_REQ`  | 1 | 1 | Presenting transaction; held while `stall_i` |
| `S_WAIT` | 1 | 0 | Transaction accepted; awaiting `ack/err/rty` |
| `S_RSP`  | 0 | 0 | Driving AXI-Lite B or R until requester accepts |

---

## Behaviour

- **Single-outstanding.** v1.0 issues exactly one Wishbone transaction at a
  time. The pipelined `stall_i` protocol is still used so the master is
  compatible with B4 pipelined slaves, but no second STB is launched
  while a response is pending.
- **Auto-retry on `rty_i`.** No retry limit; the master will spin
  indefinitely if a slave keeps replying `rty_i`. Acceptable for unit
  testing — wire a watchdog at the requester for production use.
- **Error propagation.** `err_i` -> `SLVERR` on the matching AXI-Lite
  response channel.
- **Reads drive `sel_o = {B{1'b1}}`.** Writes pass `wstrb` straight
  through to `sel_o`.
- **Tags.** `lock_o`, `tga_o`, `tgc_o` are tied 0. Wire them out as
  parameters if a peer needs them.

---

## Verification

| File | What it does |
|------|--------------|
| `hvl/wishbone_generic_master_tb.sv` | Self-checking directed TB with 8 tests. Includes a programmable Wishbone B4 slave model (stall cycles, response delay, ack/err/rty selection, rty-then-ack toggle). |

Test summary:

| # | Scenario | Expected |
|---|----------|----------|
| T1 | AXI write, zero-latency `ack_i` | BRESP=OKAY; slave latches addr/wdata/wstrb |
| T2 | AXI read, zero-latency `ack_i`, slave returns `DEAD_BEEF` | RRESP=OKAY; RDATA=DEAD_BEEF |
| T3 | Write with 3-cycle `stall_i` | Master holds STB; BRESP=OKAY |
| T4 | Read with 4-cycle deferred ack | RDATA latched after WAIT; RRESP=OKAY |
| T5 | Write where slave returns `err_i` | BRESP=SLVERR |
| T6 | Write where slave returns `rty_i` once, then `ack_i` | Master auto-retries; BRESP=OKAY |
| T7 | Back-to-back write then read | Both complete in order; correct data |
| T8 | Read at high address | `last_addr` reflects `0xFFFFFFFC` |

---

## Known Issues / TODO

- Multi-outstanding pipelined mode (issue STB while WAIT pending) —
      requires a small transaction-ID FIFO between REQ and RSP.
- Optional retry limit (`MAX_RETRIES` parameter) to bound liveness
      in the face of a stuck slave.
- Coverage: drive AW/W in different orders (W-first, AW-first) in
      the TB.
- Wire `lock_o`/`tga_o`/`tgc_o` out through optional parameters
      once a peer that consumes them lands.

---

## Author

Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---

## Revision History

| Version | Date       | Commit    | Author | Notes                                                                                                                                                       |
|---------|------------|-----------|--------|-------------------------------------------------------------------------------------------------------------------------------------------------------------|
| v1.0    | 2018-XX-XX | (pre-vc)  | KDG    | Initial 44-line port-list-only stub. README described Wishbone B3 with no testbench.                                                                        |
| v2.0    | 2026-05-14 | `25bc523` | KDG    | Full B4 pipelined master implementation with AXI4-Lite slave request interface; 4-state FSM; auto-retry on `rty_i`; `err_i` -> SLVERR. TB rewritten with WB slave model + 8 directed tests. README rewritten. |
