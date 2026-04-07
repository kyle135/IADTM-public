# mips32_1x4 — Quad-Core MIPS32 CPU Complex

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

## Revision History

| Rev | Date | Author | Description |
| --- | ---------- | ------ | ----------- |
| 0.1 | 2026-04-06 | Kyle D. Gilsdorf | Initial quad-core complex: `mips32_1x4`, `ahb_arbiter`, `ahb_decoder`, `ahb_to_mig`, `quad_mips32_soc` stubs added |
| 0.2 | 2026-04-06 | Kyle D. Gilsdorf | `mips32_1x4` top-level completed: 4× `mips32_1` cores, I-bus arbiter, D-bus arbiter, AHB decoder, boot ROM stub, peripheral and DDR master ports |

---

## Table of Contents

1. [Overview](#overview)
2. [Directory Structure](#directory-structure)
3. [Architecture](#architecture)
   - [System Context](#system-context)
   - [Internal Block Diagram](#internal-block-diagram)
   - [Memory Map](#memory-map)
   - [Clock Domains](#clock-domains)
   - [AHB Bus Topology](#ahb-bus-topology)
   - [Top-Level Interface](#top-level-interface)
   - [Module Hierarchy](#module-hierarchy)
4. [Module Descriptions](#module-descriptions)
   - [mips32_1x4](#mips32_1x4-1)
   - [ahb_arbiter](#ahb_arbiter-1)
   - [ahb_decoder](#ahb_decoder-1)
   - [ahb_to_mig](#ahb_to_mig-1)
   - [quad_mips32_soc](#quad_mips32_soc-1)
5. [Known Issues and Recommendations](#known-issues-and-recommendations)
6. [Parameters](#parameters)

---

## Overview

`mips32_1x4` is a 4-core MIPS32 CPU complex instantiated as a single synthesisable module. It aggregates four `mips32_1` pipelines, a shared instruction-bus AHB arbiter, a shared data-bus AHB arbiter, and an AHB address decoder exposing a boot ROM slot, a peripheral port, and a DDR data port to the upstream system.

The complex is clock-domain isolated: it accepts a single `cpu_clk` that is independent of the DDR memory controller clock and PCIe user clock. All CDC crossings are expected to be handled by the upstream system-level arbiter or AXI/AHB bridges.

> **Current Status (Rev 0.2):** RTL complete. Not yet simulated at the complex level. Individual core (`mips32_1`) UVM regression: `288/288 pass, UVM_ERROR=0`.

---

## Directory Structure

```
mips32_1x4/
├── hdl/
│   ├── mips32_1x4.sv          ← CPU complex top-level (this unit)
│   ├── ahb_arbiter.sv         ← Parameterized N-master AHB-Lite round-robin arbiter
│   ├── ahb_decoder.sv         ← AHB-Lite address decoder (3 slaves)
│   ├── ahb_to_mig.sv          ← AHB-Lite → MIG native interface bridge
│   └── quad_mips32_soc.sv     ← Full SoC integration stub (PCIe + DDR + cores)
└── README.md
```

---

## Architecture

### System Context

`mips32_1x4` sits between the four MIPS32 cores and the upstream system-level interconnect (e.g., `fpga_top.sv` on the XCK70T). The upstream is responsible for:

1. Combining the CPU complex instruction port (`i_*`) with the PCIe AHB master through a second-level arbiter to reach DDR.
2. Combining the CPU complex data DDR port (`d_*`) likewise.
3. Routing the peripheral port (`p_*`) to UART, timer, mailbox, and other low-speed peripherals.
4. Providing the `cpu_clk` (e.g., an MMCM output separate from the MIG UI clock).

```
  ┌────────────────────────────────────────────────────────────────────────────────────┐
  │                            fpga_top (XCK70T)                                       │
  │                                                                                    │
  │   ┌──────────────────┐  i_*    ┌──────────────────┐      ┌───────────────────┐    │
  │   │                  │ ──────► │  System I/D-bus  │      │    MIG DDR2       │    │
  │   │  mips32_1x4      │  d_*    │  Arbiter (future)│ ───► │   Controller      │    │
  │   │  (this unit)     │ ──────► │  + PCIe AHB      │      └───────────────────┘    │
  │   │                  │  p_*    │  master           │                               │
  │   │                  │ ──────►  └──────────────────┘                               │
  │   │   cpu_clk        │                                                             │
  │   │   cpu_rstn       │  ──── Peripheral Bus ────────────────────► UART/Timer/etc  │
  │   └──────────────────┘                                                             │
  │                                                                                    │
  │   ┌──────────────────┐                                                             │
  │   │   PCIe Gen2 x4   │ ──────────────────────────────────────────► DDR only       │
  │   └──────────────────┘ (bypasses mips32_1x4 entirely)                             │
  └────────────────────────────────────────────────────────────────────────────────────┘
```

### Internal Block Diagram

```
                               mips32_1x4
  ┌──────────────────────────────────────────────────────────────────────┐
  │                                                                      │
  │  ┌───────────┐  i_HSEL/HADDR/...   ┌────────────────────┐           │
  │  │ mips32_1  │ ──────────────────► │                    │ i_*  ─────►│──► (upstream)
  │  │  core[0]  │  d_HSEL/HADDR/...   │  u_i_arb           │           │
  │  └───────────┘ ─────────┐          │  (ahb_arbiter N=4) │           │
  │                          │          └────────────────────┘           │
  │  ┌───────────┐           │                                           │
  │  │ mips32_1  │ ──── i_* ─┤                                           │
  │  │  core[1]  │           │                                           │
  │  └───────────┘ ──── d_* ─┤  ┌─────────────────────┐                 │
  │                          │  │                     │                 │
  │  ┌───────────┐           ├─►│  u_d_arb            │                 │
  │  │ mips32_1  │ ──── i_* ─┤  │  (ahb_arbiter N=4)  │                 │
  │  │  core[2]  │           │  └─────────────────────┘                 │
  │  └───────────┘ ──── d_* ─┤           │ w_darb_*                     │
  │                          │           ▼                              │
  │  ┌───────────┐           │  ┌─────────────────────┐                 │
  │  │ mips32_1  │ ──── i_* ─┘  │  u_decoder          │                 │
  │  │  core[3]  │              │  (ahb_decoder)       ├──── p_*  ──────►│──► (peripherals)
  │  └───────────┘ ──── d_* ───►│                     ├──── d_*  ──────►│──► (DDR)
  │                             │  s0: boot ROM (int) │                 │
  │                             │  s1: p_* port       │                 │
  │                             │  s2: d_* port       │                 │
  │                             └─────────────────────┘                 │
  │                                      │ w_boot_*                     │
  │                             ┌────────┘                              │
  │                             │  Boot ROM stub                        │
  │                             │  (HRDATA=0 / HREADY=1)               │
  └──────────────────────────────────────────────────────────────────────┘
```

### Memory Map

The AHB decoder inside `mips32_1x4` implements the following data-bus address map (configurable via parameters):

| Address Range | Size | Target | Port |
| ------------- | ---- | ------ | ---- |
| `0x0000_0000` .. `0x0000_FFFF` | 64 KB | Boot ROM | Internal stub |
| `0x1000_0000` .. `0x1000_FFFF` | 64 KB | Peripherals | `p_*` (external) |
| `0x8000_0000` .. `0x8FFF_FFFF` | 256 MB | DDR2 | `d_*` (external) |

The **instruction bus** (`i_*`) is not decoded internally — it exits `mips32_1x4` as a single AHB master and is expected to reach DDR via the upstream system arbiter (all instruction fetches resolve to the DDR region after the boot ROM is copied to DRAM or BRAM at boot time, or via PC-relative boot ROM aliased at `0x1FC0_0000`).

> **Known Gap:** The MIPS32 reset vector is `0x1FC0_0000` (kseg1, uncached). This address range is not currently mapped in the decoder. See [Known Issues](#known-issues-and-recommendations).

### Clock Domains

| Domain | Source | Used by |
| ------ | ------ | ------- |
| `cpu_clk` | External MMCM / BUFG | All four `mips32_1` cores, both arbiters, decoder |
| `mig_ui_clk` | MIG DDR2 controller | Not present in this module — upstream responsibility |
| `pcie_user_clk` | PCIe IP | Not present in this module — upstream responsibility |

All signals crossing from `cpu_clk` to `mig_ui_clk` must be synchronized upstream. The `ahb_to_mig` bridge provides the crossing point when used in the full SoC context.

### AHB Bus Topology

```
                    INSTRUCTION BUS                DATA BUS
                    ───────────────                ─────────────────────
  core[0].i_* ──┐                   core[0].d_* ──┐
  core[1].i_* ──┤                   core[1].d_* ──┤
  core[2].i_* ──┤  u_i_arb (N=4)   core[2].d_* ──┤  u_d_arb (N=4)
  core[3].i_* ──┘  Round-Robin      core[3].d_* ──┘  Round-Robin
                      │                                  │
                      ▼                                  ▼
                    i_* ──── (external) ─────     u_decoder
                                                  ├── s0: Boot ROM (internal)
                                                  ├── s1: p_* (external)
                                                  └── s2: d_* (external)
```

**Arbitration policy:** Round-robin with back-pressure. A master asserts `HSEL=1` and `HTRANS != IDLE` as a request. The arbiter grants one master per transaction and holds the grant until `s_HREADY` returns, then advances to the next requester in round-robin order. Non-requesting masters receive `HREADY=1` (not stalled).

### Top-Level Interface

**Module:** `mips32_1x4` — **File:** `hdl/mips32_1x4.sv`

```
                            ┌──────────────────────────────────────┐
        cpu_clk   ─────────►│                                      │
        cpu_rstn  ─────────►│            mips32_1x4                │
                            │                                      │
  i_HRDATA[31:0] ──────────►│  Instruction-bus                     ├──► i_HSEL
        i_HREADY ──────────►│  AHB master                         ├──► i_HWRITE
                            │  (→ upstream DDR arbiter)           ├──► i_HTRANS[1:0]
                            │                                      ├──► i_HSIZE[2:0]
                            │                                      ├──► i_HPROT[3:0]
                            │                                      ├──► i_HADDR[31:0]
                            │                                      ├──► i_HWDATA[31:0]
                            │                                      │
  d_HRDATA[31:0] ──────────►│  Data DDR-window                     ├──► d_HSEL
        d_HREADY ──────────►│  AHB master                         ├──► d_HWRITE
                            │  (→ upstream DDR arbiter)           ├──► d_HTRANS[1:0]
                            │                                      ├──► d_HSIZE[2:0]
                            │                                      ├──► d_HADDR[31:0]
                            │                                      ├──► d_HWDATA[31:0]
                            │                                      │
  p_HRDATA[31:0] ──────────►│  Peripheral                          ├──► p_HSEL
        p_HREADY ──────────►│  AHB master                         ├──► p_HWRITE
                            │  (→ upstream peripheral bus)        ├──► p_HTRANS[1:0]
                            │                                      ├──► p_HSIZE[2:0]
                            │                                      ├──► p_HADDR[31:0]
                            │                                      ├──► p_HWDATA[31:0]
                            └──────────────────────────────────────┘
```

### Module Hierarchy

```
mips32_1x4
├── gen_core[0].u_core    mips32_1        Core 0 — full MIPS32 pipeline
├── gen_core[1].u_core    mips32_1        Core 1
├── gen_core[2].u_core    mips32_1        Core 2
├── gen_core[3].u_core    mips32_1        Core 3
├── u_i_arb               ahb_arbiter     Instruction-bus round-robin arbiter (N=4)
├── u_d_arb               ahb_arbiter     Data-bus round-robin arbiter (N=4)
└── u_decoder             ahb_decoder     Data-bus address decoder (3 slaves)
    ├── (s0) Boot ROM stub               (combinational: HRDATA=0, HREADY=1)
    ├── (s1) p_* port                    → external peripheral bus
    └── (s2) d_* port                    → external DDR arbiter
```

---

## Module Descriptions

### `mips32_1x4`

The CPU complex top-level. Instantiates four `mips32_1` cores in a `generate` loop, connects per-core `i_*` signals to the instruction arbiter and per-core `d_*` signals to the data arbiter. The boot ROM stub returns `32'h0000_0000` (NOP: `sll $0,$0,0`) with `HREADY=1` for any access in the boot ROM window.

---

### `ahb_arbiter`

**File:** `hdl/ahb_arbiter.sv`

Parameterized N-master AHB-Lite round-robin arbiter. Key behaviour:

- Request detection: `request[i] = m_HSEL[i] && (m_HTRANS[i*2+:2] != 2'b00)`
- Grant FSM: advances to `next_grant()` when the slave asserts `HREADY` or the bus is idle
- `next_grant()` function: starting from `last_grant + 1`, scans forward (wrapping) for first requester
- Address-phase mux: `s_HSEL`, `s_HWRITE`, `s_HTRANS`, `s_HSIZE`, `s_HPROT`, `s_HADDR` driven from `grant_r` index
- Data mux: `s_HWDATA` from same grant index (held stable because grant persists until `HREADY`)
- Response: `m_HRDATA[i]` = `s_HRDATA` broadcast to all; `m_HREADY[i]` = `s_HREADY` for granted master, `1` for idle masters, `0` for waiting requesters

**Parameters:**

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `N` | 4 | Number of masters |
| `A` | 32 | Address width |
| `D` | 32 | Data width |

---

### `ahb_decoder`

**File:** `hdl/ahb_decoder.sv`

AHB-Lite address decoder for three slaves. Combinational address-phase decode using base/mask comparison:

```
  sel_boot = m_HSEL && ((m_HADDR & BOOT_MASK) == BOOT_BASE)
  sel_peri = m_HSEL && ((m_HADDR & PERI_MASK) == PERI_BASE)
  sel_ddr  = m_HSEL && ((m_HADDR & DDR_MASK)  == DDR_BASE)
```

All address-phase signals (`HWRITE`, `HTRANS`, `HSIZE`, `HADDR`, `HWDATA`) are broadcast to all slaves; only `HSEL` differs. Response mux (`m_HRDATA`, `m_HREADY`) is combinational priority-encoded: DDR > Peripherals > Boot ROM > default (idle, `HREADY=1`).

**Default Parameters:**

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `BOOT_BASE` | `0x0000_0000` | Boot ROM base address |
| `BOOT_MASK` | `0xFFFF_0000` | Boot ROM mask (64 KB window) |
| `PERI_BASE` | `0x1000_0000` | Peripheral base address |
| `PERI_MASK` | `0xFFFF_0000` | Peripheral mask (64 KB window) |
| `DDR_BASE` | `0x8000_0000` | DDR base address |
| `DDR_MASK` | `0xF000_0000` | DDR mask (256 MB window) |

---

### `ahb_to_mig`

**File:** `hdl/ahb_to_mig.sv`

AHB-Lite (32-bit) to MIG native interface (128-bit, 4:1 PHY ratio) bridge. Provides:

- Address-phase capture register (`cap_valid`, `cap_write`, `cap_addr`, `cap_size`)
- 5-state FSM: `S_IDLE → S_ADDR_PHASE → S_CMD → S_CMD_WRITE → S_WAIT_RD`
- Byte-lane mask generation for sub-word writes
- 32-bit slice extraction from 128-bit read data using address `[3:2]` bits
- Drives `HREADY` low while waiting for MIG `app_rdy` / `app_rd_data_valid`

**Parameters:**

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | AHB address width |
| `D` | 32 | AHB data width |
| `MD` | 128 | MIG data width |
| `MA` | 28 | MIG address width |

---

### `quad_mips32_soc`

**File:** `hdl/quad_mips32_soc.sv`

Full SoC integration stub for the XCK70T target. Intended to wrap `mips32_1x4`, `ahb_to_mig`, the upstream system arbiter, PCIe TLP bridge, and boot ROM / peripheral logic into a single module. As of Rev 0.2 this file is a **work-in-progress skeleton** — the port list has a syntax error (wire declarations mixed into the port list) and the instantiation section is incomplete.

**Do not synthesise `quad_mips32_soc` in its current state.** Use `mips32_1x4` directly from `fpga_top.sv` instead.

---

## Known Issues and Recommendations

### CRITICAL — `quad_mips32_soc` Has Invalid Port List Syntax

**File:** `hdl/quad_mips32_soc.sv`, lines 36–44

Wire declarations (`wire peri_HSEL`, etc.) appear inside the module port list delimiters (between `(` and `)`). This is a SystemVerilog syntax error that will prevent elaboration.

- **Recommendation:** Move the peripheral wire declarations to the module body after the port list closes, and replace the port definitions with proper `inout`/`output`/`input` direction specifications.

---

### CRITICAL — MIPS32 Reset Vector `0x1FC0_0000` Not Mapped in Data Decoder

**File:** `hdl/mips32_1x4.sv` (via `ahb_decoder`)

The MIPS32 architectural reset vector is `0x1FC0_0000` (kseg1, uncached boot ROM). The data bus decoder in `mips32_1x4` maps boot ROM at `0x0000_0000`. All instruction fetches go through the `i_*` instruction AHB port (not the data decoder), so instruction fetch at reset is not affected. However, any data-bus access to the `0x1FC0_0000` region (e.g., reading constants from the boot ROM via `LW`) will miss all decoder slaves, result in a default `HREADY=1` with `HRDATA=0`, and return silently incorrect data.

- **Recommendation:** Remap `BOOT_BASE` to `0x1FC0_0000` for the data decoder, or add a second decoder slave window at `0x1FC0_0000..0x1FC0_FFFF` for a proper kseg1 boot alias. The instruction port should separately have a kseg1 entry in the upstream system arbiter/decoder routing.

---

### HIGH — Boot ROM Is a Stub Returning NOP

**File:** `hdl/mips32_1x4.sv`

```systemverilog
assign w_boot_HRDATA = {D{1'b0}};  // NOP / SLL $0,$0,0
assign w_boot_HREADY = 1'b1;
```

All boot ROM accesses silently return `32'h0000_0000`. The CPU will execute an infinite NOP loop from reset. This is intentional for early bringup but will not boot any firmware.

- **Recommendation:** Replace with an AHB BRAM controller (`blk_mem_gen` in Vivado) loaded with a `.mem` or `.coe` init file containing the boot firmware. Wire `w_boot_*` to the BRAM controller AHB slave port.

---

### HIGH — No Clock Domain Crossing Between `cpu_clk` and `mig_ui_clk`

All three AHB master ports (`i_*`, `d_*`, `p_*`) are synchronous to `cpu_clk`. The upstream system must cross these to the appropriate clock domain before they reach the MIG UI interface (`mig_ui_clk`) or the PCIe user logic clock.

- **Recommendation:** Insert an AHB asynchronous bridge (or AHB-to-AXI + AXI CDC) between `mips32_1x4`'s `i_*`/`d_*` ports and the `ahb_to_mig` bridge. Vivado's AXI SmartConnect with async option is the simplest production path.

---

### HIGH — `ahb_arbiter` `next_grant()` Uses `disable` for Loop Break

**File:** `hdl/ahb_arbiter.sv`

```systemverilog
disable next_grant;  // SystemVerilog: break
```

`disable` on a function name is legal SystemVerilog (IEEE 1800-2012 §12.8) but is rejected by some FPGA synthesis tools and flagged by strict linters as non-synthesisable. Xilinx Vivado 2023.2 accepts it, but this may fail on other toolchains.

- **Recommendation:** Replace with an explicit priority encoder implemented as a `for` loop with a found-flag variable, avoiding `disable` entirely.

---

### HIGH — `ahb_decoder` Response Mux Is Combinational Without Data-Phase Tracking

**File:** `hdl/ahb_decoder.sv`

The response mux (`m_HRDATA`, `m_HREADY`) is purely combinational and resolves based on the *current* address-phase slave select lines (`sel_boot`, `sel_peri`, `sel_ddr`). In a pipelined AHB-Lite transaction, the data phase occurs one cycle after the address phase. If `HREADY=1` immediately (e.g., boot ROM stub), then the address and data phases are coincident and this is correct. However, for slaves with multi-cycle latency (DDR), the address phase select signals may have advanced to the *next* address by the time the data phase `HRDATA` arrives, steering the response mux to the wrong slave.

The partially-implemented `data_phase_sel` register in the decoder is left with an empty `always` block and no logic.

- **Recommendation:** Complete the `data_phase_sel` register: latch `{sel_boot, sel_peri, sel_ddr}` on every asserted `HREADY` (end of previous data phase), and drive the response mux from `data_phase_sel` rather than the current address-phase combinational signals.

---

### HIGH — No Inter-Core Synchronisation or Coherency

The four `mips32_1` cores share the data AHB bus via the round-robin arbiter but have no cache coherency protocol, shared memory ordering, or inter-core signalling mechanism. Two cores writing to the same address will produce undefined ordering. The LL/SC (`LL` / `SC`) atomics within a single core work only because that core's `data_memory` module tracks the linked address — this tracking is not visible to other cores.

- **Recommendation:** For multi-core software, implement: (a) a per-core LL reservation register with bus-snooping invalidation, or (b) a software-enforced critical section using a peripheral mailbox/spinlock register. Add a core-ID register (read via MFC0 or a peripheral window read) so software can identify which core it is running on.

---

### MEDIUM — `ahb_arbiter` Does Not Support AHB-Lite BUSY or SEQ Transfers

Only `HTRANS = NONSEQ` (single-beat) and `IDLE` are issued by the `mips32_1` cores. The arbiter will hold a grant correctly during a burst if a master issues `SEQ`, but this path is untested. The instruction memory and data memory modules never issue `BUSY` or `SEQ` transfers.

- **Recommendation:** Add a simulation assertion that masters only issue `NONSEQ` or `IDLE`, and document that burst/busy support is not guaranteed.

---

### MEDIUM — `quad_mips32_soc` Instantiation Has Incorrect/Duplicate Wire Names

**File:** `hdl/quad_mips32_soc.sv`, core `generate` block

Data-port connections use `w_w_core_data_HADDR` / `w_w_core_data_HWDATA` / `w_w_core_data_HRDATA` / `w_w_core_data_HREADY` (double `w_` prefix) while the declared wires use `w_data_*`. This will cause undeclared-net errors on elaboration.

- **Recommendation:** The `quad_mips32_soc` file should be treated as a high-level architecture document and design scratchpad until it is formally brought up to elaboration quality. Use `mips32_1x4` for all downstream integrations.

---

### LOW — Peripheral Port Has No HPROT Forwarded

**File:** `hdl/mips32_1x4.sv`

The `p_*` peripheral port does not expose `p_HPROT`. The `ahb_decoder` forwards `HPROT` to slave 1's slave port internally, but the `mips32_1x4` module port list does not include a `p_HPROT` output. If the peripheral slave needs to distinguish privileged from user-mode accesses, `HPROT` is unavailable.

- **Recommendation:** Add `output wire [3:0] p_HPROT` to the `mips32_1x4` port list and connect it from the decoder slave 1 `s1_HPROT` (add that port to `ahb_decoder` as well).

---

### LOW — DDR Data Port Has No HPROT Forwarded

Same issue as above for the `d_*` DDR data port — `d_HPROT` is absent from the `mips32_1x4` port list.

- **Recommendation:** Add `output wire [3:0] d_HPROT` and connect it from the decoder slave 2 output.

---

## Parameters

### `mips32_1x4`

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | AHB address width (bits) — must match `mips32_1.A` |
| `D` | 32 | AHB data width (bits) — must match `mips32_1.D` |
| `O` | 5 | GPR / coprocessor register address width — must match `mips32_1.O` |

### `ahb_arbiter`

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `N` | 4 | Number of masters |
| `A` | 32 | Address width |
| `D` | 32 | Data width |

### `ahb_decoder`

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | Address width |
| `D` | 32 | Data width |
| `BOOT_BASE` | `32'h0000_0000` | Boot ROM base |
| `BOOT_MASK` | `32'hFFFF_0000` | Boot ROM mask |
| `PERI_BASE` | `32'h1000_0000` | Peripheral base |
| `PERI_MASK` | `32'hFFFF_0000` | Peripheral mask |
| `DDR_BASE` | `32'h8000_0000` | DDR base |
| `DDR_MASK` | `32'hF000_0000` | DDR mask (256 MB) |

### `ahb_to_mig`

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | AHB address width |
| `D` | 32 | AHB data width |
| `MD` | 128 | MIG data width (must be `D × PHY_RATIO`) |
| `MA` | 28 | MIG address width |

---

*It's All Digital To Me © 2018 Kyle D. Gilsdorf — CC BY 4.0*
