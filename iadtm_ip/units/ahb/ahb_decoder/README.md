# ahb_decoder

**Unit path:** `iadtm_ip/units/ahb/ahb_decoder`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Parameterized AHB-Lite decoder and slave multiplexor with a default slave: routes one
AHB-Lite master to N slaves. From `HADDR` in the address phase it drives one-hot slave
selects; in the data phase it returns the selected slave's `HREADYOUT`, `HRDATA` and
`HRESP` to the master, and its `HREADY` output is also every slave's `HREADY` input. An
active transfer to an address no slave decodes gets AHB-Lite's two-cycle ERROR response.

It is the library form of the IADTM_1000 catalog's `ahb/ahb_decoder` slot (`FAB-01`,
`MEM-03`), and the AHB counterpart of [`apb_decoder`](../../apb/apb_decoder/README.md).
`cpu/mips32_1x2` has its own fixed three-window `ahb_decoder` (boot ROM, peripherals,
DDR) with no error response; this unit does not replace it yet.

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052)

---

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/ahb_decoder.sv` | `ahb_decoder` | Decode, data-phase response mux, default slave |

---

## Module: `ahb_decoder`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | 4 | Number of slaves, at least 1 |
| `A` | 32 | AHB address width |
| `D` | 32 | AHB data width |
| `SLOT_LSB` | 12 | Default map: each slave gets 2**`SLOT_LSB` bytes |
| `BASE` | default map | `N*A` bits; slave *i*'s base address in `BASE[i*A +: A]` |
| `MASK` | default map | `N*A` bits; slave *i*'s decode mask in `MASK[i*A +: A]` |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `i_clk`, `i_rst_n` | input | `HCLK`; `HRESETn`, active-low synchronous |
| `i_hsel` | input | This bus selected; tie high when the decoder is alone, or drive from an upstream decoder |
| `i_haddr[A-1:0]`, `i_htrans[1:0]` | input | From the master (address phase) |
| `o_hready`, `o_hrdata[D-1:0]`, `o_hresp` | output | To the master; `o_hready` also to every slave's `HREADY` |
| `o_hselx[N-1:0]` | output | One-hot slave selects (address phase) |
| `i_s_hreadyout[N-1:0]`, `i_s_hrdata[N*D-1:0]`, `i_s_hresp[N-1:0]` | input | From the slaves; slave *i*'s read data in `i_s_hrdata[i*D +: D]` |

`HWRITE`, `HSIZE`, `HBURST`, `HPROT`, `HTRANS`, `HADDR` and `HWDATA` go from the master to
every slave directly; only the selects and the response pass through the decoder.

### Behavior

- **Decode.** Slave *i* is addressed when `(HADDR & MASK[i]) == BASE[i]`; `o_hselx[i]` is
  high when it is addressed and `i_hsel` is high, whatever `HTRANS` is (an IDLE
  transfer selects a slave too, as AHB-Lite expects). If windows overlap, the lowest
  index wins, so a small window can be carved out of a larger one by giving it the lower
  index.
- **Default map.** Slave *i*'s window starts at *i* × 2**`SLOT_LSB`, and only the index bits
  `[SLOT_LSB +: clog2(N)]` are decoded, so the map repeats through the higher address bits.
  When N is not a power of two, the slots from N up to the next power of two are
  unmapped; with `N = 1` every address reaches the slave.
- **Data phase.** The response comes from the slave selected in the address phase that the
  last `HREADY` high completed (a registered one-hot select), not from `o_hselx`, which
  already shows the next address phase. So a slow slave's wait states hold the next
  address phase, whichever slave it is for.
- **Default slave.** An address no slave decodes, with `i_hsel` high:
  - NONSEQ or SEQ: two-cycle ERROR. `HREADY` low and `HRESP` high, then `HREADY` and
    `HRESP` high; `HRDATA = 0`.
  - IDLE or BUSY: zero-wait OKAY.
- A data phase with no transfer behind it (after reset, or after an address phase with
  `i_hsel` low) completes at once: `HREADY = 1`, `HRESP = 0`, `HRDATA = 0`.

### Example

```systemverilog
// Slave 0: APB bridge, 4 KiB at 0x0000; slave 1: SRAM, 4 KiB at 0x1000 ({slave 1, 0})
ahb_decoder #(
    .N    ( 2 ), .A ( 16 ), .D ( 32 ),
    .BASE ( {16'h1000, 16'h0000} ),
    .MASK ( {16'hF000, 16'hF000} )
) u_ahb_decoder (
    .i_clk         ( hclk    ), .i_rst_n  ( hresetn ),
    .i_hsel        ( 1'b1    ), .i_haddr  ( haddr   ), .i_htrans ( htrans ),
    .o_hready      ( hready  ), .o_hrdata ( hrdata  ), .o_hresp  ( hresp  ),
    .o_hselx       ( hselx   ),
    .i_s_hreadyout ( {sram_hreadyout, apb_hreadyout} ),
    .i_s_hrdata    ( {sram_hrdata,    apb_hrdata}    ),
    .i_s_hresp     ( {sram_hresp,     apb_hresp}     )
);
// Each slave: HSEL = hselx[i], HREADY = hready, and HADDR/HTRANS/HWDATA/... from the master
```

---

## Verification

`hvl/ahb_decoder_tb.sv`, run with `make verilator_all`: 414,112 checks over six decoder
configurations, 20,000 transfers each, all passing (Verilator 5.052, 2026-12-13).

- **Master:** pipelined; it issues a new address phase on every cycle `HREADY` is high,
  so address and data phases overlap and a slow data phase holds the next address phase.
  Transfers are random: NONSEQ, SEQ, IDLE and BUSY, `i_hsel` low one time in ten, and
  addresses half fully random and half near a window (inside, or 4 bytes past either
  edge).
- **Slave models:** their wait states (0-3) and errors (word offset 6 of every 64-byte
  block) are functions of the address, so the master knows every cycle in advance; read
  data is computed from the slave's index and the address. While a slave owns no data
  phase it drives random `HREADYOUT`, `HRESP` and `HRDATA`, so any leak through the mux
  shows.
- **Reference decode** is written from address ranges (explicit maps) or index
  arithmetic (default maps), not from `BASE` and `MASK`.
- **Checked every clock:** `o_hselx` equals the reference select; the data phase gives
  exactly the expected sequence of `HREADY` and `HRESP` (wait cycles, the two ERROR
  cycles, the completing cycle) and the slave's read data; the default slave's two-cycle
  ERROR and zero-wait OKAY. At the end, each slave's count of transfers taken equals the
  master's count of mapped NONSEQ/SEQ transfers to it.

| Configuration | Map |
|---------------|-----|
| E0 | Default, N = 4, 4 KiB windows (A = 32, D = 32): every address maps |
| E1 | Default, N = 5, `SLOT_LSB = 8` (A = 16): slots 5-7 unmapped |
| E2 | Explicit, with gaps: 4 KiB, 256 B and 128 B windows (A = 16) |
| E3 | Explicit, overlapping: a 256 B window inside a 16 KiB one; the lower index wins; 0x4000 up unmapped (A = 16) |
| E4 | Default, N = 1, D = 8: every address reaches the slave |
| E5 | Default, N = 3, D = 64, `SLOT_LSB = 10`: index 3 unmapped |

The master drives on falling edges and samples 1 ns later, so the bench does not depend
on the order in which a simulator runs processes on the same edge. Three single-change
mutants of the decoder were each caught: the response mux steered by `o_hselx` instead
of the data-phase select (82,451 failures), a one-cycle ERROR (21,427), and the highest
index winning an overlap (6,274). [`ahb_to_apb`](../ahb_to_apb/README.md)'s bench also
runs this decoder, with a stalling slave next to the bridge.

---

## Known Issues / TODO

- One master only: this is a decoder, not a multi-master interconnect; put
  [`ahb_arbiter`](../ahb_arbiter/README.md) in front of it for several masters.
- Not yet synthesized.
- `cpu/mips32_1x2` keeps its own decoder, and it is also named `module ahb_decoder`: a build
  that needs both must rename one.

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-12-16 | `06b55526` | Kyle D. Gilsdorf | New unit: parameterized N-slave AHB-Lite decoder with base/mask windows, lowest-index priority, a data-phase response mux and a default slave with the two-cycle ERROR; self-checking bench over six configurations. |
