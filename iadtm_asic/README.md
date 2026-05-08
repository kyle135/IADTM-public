# IADTM — ASIC Development Tracking

This file is the single source of truth for ASIC-specific development across the
`iadtm_asic/` subtree. It is updated after each milestone and reflects the current
implementation state of the **IADTM_1000** ASIC target.

Legend: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Blocked

---

## Revision History

| Rev | Date | Author | Summary | Scope |
|-----|------|--------|---------|-------|
| 0.1 | 2026-05-01 | — | Initial ASIC tracking baseline; Phase 1 (`Top.sv` bugs fixed, compile-verified) | `IADTM_1000/` |

---

## Target Device — IADTM_1000

| Attribute | Value |
|-----------|-------|
| Process node | SkyWater **sky130A** (open PDK) |
| Standard cell library | `sky130_fd_sc_hd` (high-density) |
| SRAM macros | OpenRAM sky130 (Phase 3) |
| Synthesis | **Yosys** (generic `synth` → sky130 mapping) |
| Place & Route | **OpenROAD / OpenLane** |
| SerDes (PCIe, SFP) | Black-boxed — sky130 has no SerDes IP |
| DDR controller | **liteDRAM** DDR2 (Phase 3 replacement for MIG) |

---

## SoC Architecture

### CPU Complex

| Block | Module | Location |
|-------|--------|----------|
| 4× MIPS32 5-stage core + AHB arbiter | `mips32_1x2` | `iadtm_ip/units/cpu/mips32_1x2/` |
| Peripheral subsystem (GPIO, UART0, Timer0) | `periph_top` | `iadtm_ip/units/ahb/periph_top/` |
| UART1 (AXI4-MM slave) | `axim_uart` | `iadtm_ip/units/axim/axim_uart/` |
| SRAM interface controller | `sram_memory_interface` | `iadtm_ip/units/axim/axim_sram/` |
| DDR2 arbiter (I-bus + D-bus + PCIe DMA) | `ddr_arb` | `iadtm_fpga/Xilinx/XCK70T/hdl/` *(Phase 3: migrate to iadtm_ip)* |

### Memory Map

| Region | Base Address | Size | Notes |
|--------|-------------|------|-------|
| Boot ROM | `0x0000_0000` | 64 KB | Internal |
| Peripherals | `0x1000_0000` | 64 KB | periph_top |
| DDR2 | `0x8000_0000` | 256 MB | liteDRAM (Phase 3) |

### Bus Topology

```
mips32_1x2
  ├── i_* (I-bus, AHB-Lite)  ──► ddr_arb ──► DDR2 controller ──► DDR2 DRAM
  ├── d_* (D-bus, AHB-Lite)  ──► ddr_arb
  └── p_* (P-bus, AHB-Lite)  ──► periph_top (GPIO / UART0 / Timer0)

ddr_arb ◄──── pcie_endpoint (AXI-Stream TLP — black-boxed)

axim_uart (UART1) ◄──── AXI4-MM stub (fabric TBD)
sram_memory_interface ◄── strobe-based stub (fabric TBD)
```

### Deferred / Black-boxed IPs

| IP | Reason | Plan |
|----|--------|------|
| DDR2 PHY / controller | sky130 has no DDR PHY IP | Replace with liteDRAM DDR2 RTL (Phase 3) |
| PCIe Gen1/2 ×4 endpoint | sky130 has no SerDes | Permanently black-boxed; expose AXI-Stream TLP ports to top-level pins |
| SFP optical | sky130 has no GTX/GXB | Commented out; deferred to ASIC v2 or separate I/O tile |

---

## Phase Plan

### Phase 1 — RTL Baseline Fix ✅

**Goal:** Fix all compile-blocking bugs in the original `Top.sv` stub so the design
elaborates cleanly.

**Changes made:**

| File | Change |
|------|--------|
| `IADTM_1000/hdl/top.sv` | Complete rewrite: fixed 6 bugs (missing param, duplicate port names, non-existent module references, empty port maps, missing `endmodule`, dangling token) |
| `iadtm_ip/units/axim/axim_uart/hdl/axim_uart.sv` | Fixed bare URL on line 10 (missing `//` prefix, caused parse error) |

**Verification:** `vlog` elaboration passes with 0 errors from `iadtm_asic/`.

---

### Phase 2 — Full SoC Top + Yosys Flow ✅

**Goal:** Rename `top.sv` → `asic_top.sv`; expand to match both FPGA top-levels in IP
coverage; add Yosys synthesis infrastructure.

**Deliverables:**

| File | Status | Description |
|------|--------|-------------|
| `IADTM_1000/hdl/asic_top.sv` | ✅ | Full SoC top — all 7 sub-modules instantiated |
| `IADTM_1000/syn/blackbox_stubs.sv` | ✅ | Yosys black-box declarations for DDR2 controller, PCIe endpoint, AHB cache |
| `IADTM_1000/syn/asic_top.ys` | ✅ | Yosys synthesis script (read sources, hierarchy check, synth, stat, write_json) |
| `IADTM_1000/Makefile` | ✅ | `synthesize_design` / `clean` / `help` targets using Yosys pattern from `iadtm_ip/inc/tools.mk` |

**Synthesis Results (Yosys 0.63):**

```
make synthesize_design  →  [YOSYS] Done.
  syn/out/asic_top.json         63 MB  — JSON netlist (technology-independent)
  syn/out/asic_top_netlist.v    26 MB  — Verilog netlist
  syn/out/asic_top_yosys_synth.log     — Yosys synthesis log
```

**Resource Estimates — Generic Synthesis (`synth -noabc`, no PDK mapping):**

| Metric | Count |
|--------|------:|
| **Total cells (flat, incl. submodules)** | **285,422** |
| Flip-flops (all DFF/SDFF types) | 16,217 |
| Combinational logic cells | 269,196 |
| Latches (`$_DLATCH_N_`) | 5 |
| Blackbox cells (not synthesized) | 4 |
| Wires | 75,466 |
| Wire bits | 443,082 |
| Public wires | 7,009 |
| Public wire bits | 64,133 |
| Top-level ports (`asic_top`) | 37 (233 bits) |

Combinational cell breakdown:

| Cell | Count |
|------|------:|
| `$_AND_` | 108,940 |
| `$_OR_` | 72,722 |
| `$_XOR_` | 40,273 |
| `$_MUX_` | 34,014 |
| `$_NOT_` | 13,247 |

Hierarchy cell count (including submodules):

| Block | Cells (incl. sub) | Notes |
|-------|------------------:|-------|
| `asic_top` (entire flat) | 285,422 | |
| `mips32_1x2` | 2 × 890 = 1,780 local; see below | 2× MIPS32 cores |
| ↳ `mips32_1` per core | 890 | |
| ↳↳ `coprocessor_0/1` | 3,164 each | CP0 (MMU/exception) |
| ↳↳ `alu` | 1,401 | |
| ↳↳↳ `alu_multiply_divide` | 489 | |
| ↳↳↳↳ `divide` | 33,816 | Dominant contributor |
| ↳↳↳↳ `multiply` | 9,770 | |
| ↳↳ `registers` | 8,114 | Register file |
| ↳↳ `data_memory` | 1,631 | |
| ↳ `ahb_arbiter` | 307 | |
| ↳ `ahb_decoder` | 131 | |
| `periph_top` | 1,380 | |
| `ddr_arb` | 999 | DDR2 arbitration |
| `axim_uart_timing_generator` | 4,556 | Baud rate gen (dominant) |
| `sram_memory_interface` | 19 | |
| `ahb_direct_mapped_cache` | 2 | **Blackboxed** |
| `ddr2_controller` | 1 | **Blackboxed** |
| `pcie_endpoint` | 1 | **Blackboxed** |

> ⚠️ **Timing Analysis:** Yosys generic synthesis (no PDK) produces **cell counts only** — no propagation delays, no critical path, no setup/hold slack.
> Real static timing analysis (STA) requires Phase 4: `synth_sky130` cell mapping with sky130 timing-annotated libraries + OpenSTA/OpenROAD.
> Rough sky130 HD estimate: 285 k generic cells → ~0.8–1.2 mm² die area (before place-and-route optimization).
>
> **Warning:** `axim_uart_transmitter` has a conflicting-drivers DRC warning on `clk_positive_edge_detect` (latch vs. AND gate). Investigate before tapeout.

**Yosys 0.63 Compatibility Fixes Applied to `iadtm_ip/`:**

| File | Fix |
|------|-----|
| `mips32_1/alu/hdl/alu_{add_subtract,compare,count,logical,multiply_divide,shift}.sv` | Removed dead `import mips32_1_hdl_pkg::*;` in module body |
| `mips32_1/program_counter/hdl/program_counter.sv` | Removed dead `import mips32_1_hdl_pkg::*;` in module body |
| `mips32_1/data_memory/hdl/data_memory.sv` | Moved `import mips32_1_hdl_pkg::*;` from module-header to file-level |
| `mips32_1/hdl/mips32_1.sv` | Removed static casts `Op_t'(expr)` (3 instances) |
| `mips32_1/instruction_decoder/hdl/instruction_decoder.sv` | Removed static casts; changed `Op_t`/`Func_t` enum types to `logic [5:0]` |
| `mips32_1/registers/hdl/registers.sv` | Renamed `registers[]` array → `gpr[]` (Yosys crash: array name = module name) |
| `math/fixed_point/*/hdl/*.sv` (8 files) | Removed `parameter string` type annotation (→ bare `parameter`) |
| `math/fixed_point/count_leading/hdl/count_leading_{ones,zeros}.sv` | Rewrote functions: old-style `input` → inline args; `return` in casez → name-assign; removed static casts `5'(expr)`, `1'(expr)`, `S'(expr)`; removed `endfunction : label` |
| `math/fixed_point/shift_rotate/hdl/shift_rotate.sv` | Removed static cast `ShiftOperation_t'(shift_type)` |

**Blackboxed Modules (Yosys 0.63 Limitations):**

| Module | Reason |
|--------|--------|
| `ddr2_controller` | MIG 7-series IP (FPGA vendor) — Phase 3: replace with liteDRAM |
| `pcie_endpoint` | PCIe endpoint with SerDes — permanently blackboxed (sky130 has no SerDes) |
| `ahb_direct_mapped_cache` | Internal `direct_mapped_cache_controller` uses packed struct `cache_entry_t` unsupported by Yosys 0.63 |

**Synthesis Exclusions:**

| File / Directory | Reason |
|------------------|--------|
| `alu_unsorted.sv` | Raw code fragment (no module declaration) |
| `coprocessor_0/hdl/{cause,processor_id,tlb}.sv` | Raw code fragments |
| `axim_uart_registers.sv` | Uninstantiated WIP (ADC/DAC copy-paste bugs) |
| `axim/{i2c,spi,bram,axis_dma,fifo,gpio}/` | Not instantiated in SoC hierarchy; contain source-level issues |

**Port interface (top-level pins):**

| Group | Ports | Notes |
|-------|-------|-------|
| Clocks / resets | `i_clk`, `i_rstn` | Board oscillator + async active-low reset |
| DDR2 ×32 | `o_ddr2_addr[12:0]`, `o_ddr2_ba[2:0]`, `o_ddr2_ck_p/n[1:0]`, `o_ddr2_cke/cs_n/odt[1:0]`, `o_ddr2_ras_n/cas_n/we_n`, `o_ddr2_dm[3:0]`, `t_ddr2_dq[31:0]`, `t_ddr2_dqs_p/n[3:0]` | x32 JEDEC DDR2 physical |
| PCIe ×4 | `i_pcie_refclk`, `i_pcie_perst_n`, `i_pcie_rxp/n[3:0]`, `o_pcie_txp/n[3:0]` | Black-boxed endpoint |
| SRAM | `o_sram_address[17:0]`, `t_sram_io[15:0]`, `o_sram_oe/we/ce` | Off-chip SRAM, 18-bit addr, 16-bit data |
| UART0 | `o_uart0_txd`, `i_uart0_rxd` | Via periph_top |
| UART1 | `o_uart1_txd`, `i_uart1_rxd` | Via axim_uart |
| GPIO | `o_gpio[31:0]`, `o_gpio_oe[31:0]`, `i_gpio[31:0]` | Via periph_top |
| Status | `o_ddr2_init_done`, `o_pcie_link_up`, `o_heartbeat` | Monitoring outputs |

---

### Phase 3 — RTL Hardening (FPGA IP Replacement) ❌

**Goal:** Remove all FPGA vendor IP dependencies; replace with synthesizable RTL.

| Item | Action |
|------|--------|
| MIG DDR2 controller | Replace with **liteDRAM** DDR2 RTL; adapt `ddr_arb` to liteDRAM native interface |
| `ddr_arb.sv` | Migrate from `iadtm_fpga/Xilinx/XCK70T/hdl/` → `iadtm_ip/units/` |
| SRAM | Replace stub with **OpenRAM**-generated sky130 SRAM macro wrapper |
| Clock generation | Replace PLL with sky130 ring oscillator or external clock input |

---

### Phase 4 — OpenLane Integration ❌

**Goal:** Drive the full hardening flow through OpenLane/OpenROAD targeting sky130A.

| Deliverable | Description |
|------------|-------------|
| `IADTM_1000/pnr/config.json` | OpenLane configuration (die area, core utilization, clock period) |
| `IADTM_1000/pnr/top.sdc` | Timing constraints (clock definition, I/O delays) |
| `IADTM_1000/Makefile` target `harden` | Invokes OpenLane `flow.tcl` |
| DRC/LVS signoff | Magic + Netgen under OpenLane |

---

### Phase 5 — ASIC HVL / UVM Regression ❌

**Goal:** Adapt the existing `iadtm_ip` UVM regression infrastructure to target `asic_top`.

| Deliverable | Description |
|------------|-------------|
| `IADTM_1000/hvl/` | ASIC-specific testbench top, VIPs for DDR2 and PCIe black-box BFMs |
| `IADTM_1000/Makefile` target `sim` | Runs QuestaSim / Verilator UVM regression |
| Gate-level sim | Post-synthesis netlist simulation with SDF back-annotation |

---

## Directory Structure

```
iadtm_asic/
├── README.md                        ← this file
├── Discrete/                        ← discrete / stand-alone ASIC experiments
└── IADTM_1000/
    ├── doc/
    │   └── CHIP_DESIGN_REV0.vsdx    ← block diagram (Visio)
    ├── hdl/
    │   └── asic_top.sv              ← SoC top-level (Phase 2)
    ├── syn/                         ← Yosys synthesis scripts (Phase 2)
    │   ├── blackbox_stubs.sv
    │   └── asic_top.ys
    ├── pnr/                         ← OpenLane P&R config (Phase 4)
    ├── hvl/                         ← ASIC-specific HVL testbenches (Phase 5)
    └── Makefile                     ← top-level build entry point (Phase 2)
```

---

## Build Quick Reference

```bash
# (Phase 2+) Yosys generic synthesis
cd iadtm_asic/IADTM_1000
make synthesize_design

# (Phase 4+) OpenLane full hardening pass
make harden

# Clean all generated outputs
make clean
```

---

## Known Issues / Pre-existing Bugs

| File | Issue | Owner |
|------|-------|-------|
| `iadtm_ip/units/axim/axim_uart/hdl/axim_uart_registers.sv` | Undeclared `DAY`/`MONTH`/`YEAR`/`HOUR`/`MINUTE`/`SECOND` variables; missing AXI port bindings (`axim_arready`, `axim_rresp`, etc.) | Pre-existing — tracked in top-level `README.md` |
