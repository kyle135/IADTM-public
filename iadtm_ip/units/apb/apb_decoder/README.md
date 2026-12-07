# apb_decoder

**Unit path:** `iadtm_ip/units/apb/apb_decoder`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Parameterized APB address decoder that routes one APB master to N slaves. It drives
the one-hot `pselx` bus the repository's APB slaves already take (`O = N`, `I` = slave
index) and muxes the selected slave's `PREADY`, `PRDATA` and `PSLVERR` back to the
master. It replaces the decode that each board's `apb_peripherals.sv` writes by hand
(`paddr[8:6]` into a one-hot select, response mux, SLVERR for unused slots), and
generalizes [`apb_io_decoder`](../apb_io_decoder/README.md), a fixed three-slave decoder
for the Basys 2 I/O set.

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052 and 5.048,
and Icarus Verilog 11.0; Vivado and Quartus synthesis)

---

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/apb_decoder.sv` | `apb_decoder` | Combinational decode and response mux |

---

## Module: `apb_decoder`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | 4 | Number of slaves, at least 1 |
| `A` | 32 | APB address width |
| `D` | 32 | APB data width |
| `SLOT_LSB` | 12 | Default map: each slave gets 2**`SLOT_LSB` bytes |
| `BASE` | default map | `N*A` bits; slave *i*'s base address in `BASE[i*A +: A]` |
| `MASK` | default map | `N*A` bits; slave *i*'s decode mask in `MASK[i*A +: A]` |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `i_psel`, `i_penable`, `i_paddr[A-1:0]` | input | From the master |
| `o_pready`, `o_prdata[D-1:0]`, `o_pslverr` | output | To the master |
| `o_pselx[N-1:0]` | output | One-hot slave selects |
| `i_s_pready[N-1:0]`, `i_s_prdata[N*D-1:0]`, `i_s_pslverr[N-1:0]` | input | From the slaves; slave *i*'s read data in `i_s_prdata[i*D +: D]` |

`PADDR`, `PENABLE`, `PWRITE`, `PWDATA`, `PSTRB` and `PPROT` go from the master to every
slave directly; only the select and the response pass through the decoder.

### Behavior

- **Decode.** Slave *i* is addressed when `(PADDR & MASK[i]) == BASE[i]`; `o_pselx[i]` is
  high when it is addressed and `PSEL` is high. If windows overlap, the lowest index wins,
  so at most one select is high. That lets a small window be carved out of a larger one
  by giving it the lower index.
- **Default map.** Slave *i*'s window starts at *i* × 2**`SLOT_LSB`, and only the index bits
  `[SLOT_LSB +: clog2(N)]` are decoded, so the map repeats through the higher address bits.
  `N = 8, SLOT_LSB = 6` is the boards' `paddr[8:6]` decode. When N is not a power of two,
  the slots from N up to the next power of two are unmapped; with `N = 1` every address
  reaches the slave.
- **Response.** With a slave selected, `PREADY`, `PRDATA` and `PSLVERR` are that slave's.
  With none selected (`PSEL` low, or an address no slave decodes) the bus completes at
  once: `PREADY = 1`, `PRDATA = 0`, and `PSLVERR = PSEL & PENABLE`, so an unmapped
  transfer ends with an error in its access phase.
- **Timing.** Combinational; APB holds `PSEL` and `PADDR` for the whole transfer.

### Example

```systemverilog
// Three slaves: 4 KiB at 0x0000, 256 B at 0x2000, 128 B at 0x2100 ({slave 2, 1, 0})
apb_decoder #(
    .N    ( 3 ), .A ( 16 ), .D ( 32 ),
    .BASE ( {16'h2100, 16'h2000, 16'h0000} ),
    .MASK ( {16'hFF80, 16'hFF00, 16'hF000} )
) u_apb_decoder (
    .i_psel      ( psel      ), .i_penable ( penable ), .i_paddr ( paddr ),
    .o_pready    ( pready    ), .o_prdata  ( prdata  ), .o_pslverr ( pslverr ),
    .o_pselx     ( pselx     ),
    .i_s_pready  ( {s2_pready,  s1_pready,  s0_pready}  ),
    .i_s_prdata  ( {s2_prdata,  s1_prdata,  s0_prdata}  ),
    .i_s_pslverr ( {s2_pslverr, s1_pslverr, s0_pslverr} )
);
// Each slave: .O(3), .I(index), .i_pselx(pselx), and PADDR/PWDATA/... from the master
```

---

## Verification

`hvl/apb_decoder_tb.sv`, run with `make verilator_all`: about 21,300 checks over seven
decoder configurations, each with N slave models and an APB master, plus a monitor that
compares every clock.

- **Slave models** hold a small memory, insert 0-3 wait states at random, return
  `PSLVERR` at word offsets 6 and 13 (without writing), and drive random values on
  `PREADY`, `PRDATA` and `PSLVERR` while not selected, so any leak through the response
  mux shows.
- **Reference decode** is written from address ranges (explicit maps) or index
  arithmetic (default maps), not from `BASE` and `MASK`.
- **Monitor**, every clock: `o_pselx` equals the reference select; with a slave selected
  the master sees exactly its response; with none, `PREADY = 1`, `PRDATA = 0`,
  `PSLVERR = PSEL & PENABLE`.
- **Transfers:** the first and last word of every window, aliased copies on default maps,
  unmapped addresses, back-to-back transfers between slaves with `PSEL` held high, and
  2000 random transfers with random strobes per configuration; every read and every error
  is checked against a reference memory per slave.

| Configuration | Map |
|---------------|-----|
| E0 | Default, N = 4, 4 KiB windows (A = 32, D = 32) |
| E1 | Default, N = 8, `SLOT_LSB = 6`: the board decode (A = 24) |
| E2 | Default, N = 5: slots 5-7 unmapped (A = 16) |
| E3 | Default, N = 1, D = 8: every address reaches the slave |
| E4 | Explicit, with gaps: 4 KiB, 256 B and 128 B windows (A = 16) |
| E5 | Explicit, overlapping: a 256 B window inside a 16 KiB one; the lower index wins |
| E6 | Default, N = 3, D = 64 |

The master drives on falling edges and samples 1 ns later, and the monitor checks 2 ns
after each falling edge, so the bench does not depend on the order in which a simulator
runs processes on the same edge. The bench also passes under Icarus Verilog 11.0. It was
run against 18 single-change mutants of the decoder (overlap priority, `PSEL` gating, the
unmapped response, default base and mask, the decode compare, the response mux and its
slices); every one is caught.

### Synthesis

| Tool | Configuration | Result |
|------|---------------|--------|
| Yosys 0.30 (`synth`) | defaults (N = 4, A = 32, D = 32) | 256 cells |
| Vivado 2024.2 (`make xilinx_synth`) | defaults | 70 LUTs, no registers or latches (`xc7a35tcpg236-1`) |
| Quartus 18.0 (`make altera_synth`) | defaults | 106 LEs (`EP4CGX75CF23I7`) |

With the defaults every address decodes to a slave, so both tools report the address bits
outside `[13:12]` as unused, and Quartus also `i_penable` (the unmapped error cannot occur).

---

## Known Issues / TODO

- The boards' `apb_peripherals.sv` and `apb_io_decoder` still use their own decode;
  they could be switched to this module.
- One master only: this is a decoder, not a multi-master crossbar.

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-10-25 | `0cb25f05` | Kyle D. Gilsdorf | New unit (FEAT-006): parameterized N-slave APB decoder with base/mask windows, a board-compatible default map, lowest-index priority and an error response for unmapped addresses; self-checking bench over seven configurations. |
