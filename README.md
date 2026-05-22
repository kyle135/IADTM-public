# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of commits (Rev 0.20: Altera target retargeted from Cyclone IV EP4CGX75 to Intel Arria 10 GX 1150 DK-DEV-10AX115ES; all HDL, IP, QSF/SDC/QPF rewritten for 128-bit Avalon-MM/ST; Cyclone IV project and legacy IPs removed). See [Revision History](#revision-history) at the bottom for the full change log with commit SHAs.

Legend: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Buggy

---

## SoC Prototype — Project Overview

### Goal
Prototype a **4-core MIPS32 SoC** on two PCIe FPGA carrier cards simultaneously, then evolve that prototype into a full SoC with Ethernet, PCIe DMA, DDR, cryptographic accelerators, VGA, and DisplayPort.

### Target Platforms

| Board | Device | DDR | PCIe | Toolchain | Path |
|-------|--------|-----|------|-----------|------|
| HVS HYVISION PCIe-OPT01 | Xilinx Kintex-7 XC7K70T | DDR2 256 MB (32-bit, MIG) | Gen2 ×4 | Vivado 2023.2 | `iadtm_fpga/Xilinx/XCK70T/` |
| Intel DK-DEV-10AX115ES | Intel Arria 10 GX 1150 (10AX115S2F45I1SG) | DDR4 2 GB (128-bit, EMI) | Gen2 ×4 | Quartus Prime Pro 24.1std | `iadtm_fpga/Altera/Arria10GX_10AX115/` |

### CPU Complex
- **Core:** `mips32_1x2` — 2× MIPS32 5-stage pipelined cores sharing AHB-Lite arbitration (`NUM_CORES=2`; reduced from 4 to fit EP4CGX75)
- **Instruction bus:** `i_*` AHB master → Boot ROM / DDR
- **Data bus:** `d_*` AHB master → DDR
- **Peripheral bus:** `p_*` AHB master → UART, Timer, GPIO, Interrupt Controller
- **Status:** RTL complete (Rev 0.5); integration-level simulation not yet run

### Phase Plan

| Phase | Scope | Status |
|-------|-------|--------|
| **Phase 1** | Stabilize shared IP for CPU/AHB/UART/DDR/FPU paths; repair regression script | ✅ |
| **Phase 2** | Board-agnostic SoC integration contract; vendor wrappers differ only at IP boundaries | ❌ |
| **Phase 3** | Boot ROM + bare-metal diagnostics firmware (UART console, DDR march, FPU smoke) | ❌ |
| **Phase 4** | DDR bridge validation + PCIe loopback completion on both boards | ❌ |
| **Phase 5** | Floating-point engine hardening (IEEE 754 compliance, exception policy) | ❌ |
| **Phase 6** | Timing/CDC closure; reproducible bitstream generation | ❌ |
| **Phase 7** | Board bring-up matrix: UART, DDR stress, PCIe loopback, FPU signatures | ❌ |
| **Phase 8** | Ethernet, crypto accelerators, VGA/DisplayPort integration | ❌ |

### SoC Architecture

```mermaid
graph TD
    subgraph FPGA["FPGA Top (fpga_top.sv)"]
        CLK["I_CLK_100MHZ\n100 MHz ref"] --> PLL["cpu_pll_0\n(vendor PLL)"]
        RST["I_CPU_RESET_N"] --> RSTSYNC["2-FF reset sync"]
        PLL -->|"w_cpu_clk 100 MHz"| RSTSYNC
        RSTSYNC -->|"cpu_rstn"| CPU

        subgraph SoC["MIPS32 SoC"]
            CPU["mips32_1x2\n2-core MIPS32\nNUM_CORES=2"]
            AHB["ahb_arbiter\n3:1 round-robin"]
            PERIPH["periph_top\nUART · Timer · GPIO · IRQ"]
            BOOT["boot_rom_ahb\n64 KB @ 0x1FC0_0000"]
            CPU -->|"i_AHB — fetch"| AHB
            CPU -->|"d_AHB — data"| AHB
            CPU -->|"p_AHB — periph"| AHB
            AHB --> PERIPH
            AHB --> BOOT
        end

        subgraph Mem["Memory Subsystem"]
            DDARB["ddr_arb\n4-port 128-bit"]
            CDC["ddr_local_async_bridge\nCDC (Gray pointers)"]
            DDRIP["DDR4 / DDR2\nEMIF / MIG IP"]
            DDARB --> CDC
            CDC --> DDRIP
        end

        subgraph PCIe["PCIe Gen2 ×4"]
            PCIEIP["pcie_0 Hard IP"]
            LB["pcie_bar0_loopback\n4 KB scratchpad @ BAR0"]
            PCIEIP --> LB
        end

        AHB -->|"DDR Port 1\n(data)"| DDARB
        AHB -->|"DDR Port 0\n(instr fetch)"| DDARB
        LB -->|"DDR Port 3"| DDARB
        PLL -->|"w_ddr_clk"| DDRIP
    end

    HOST["PCIe Host (x86)"] <-->|"Gen2 ×4\n5 GT/s/lane"| PCIEIP
    DRAM["DDR4 SO-DIMM\n2 GB (Altera)\nor DDR2 256 MB (Xilinx)"] <--> DDRIP
    UART_IO["UART header"] <--> PERIPH
    LEDS["O_LED[3:0]"] --- SoC

    style FPGA fill:#f0f4ff,stroke:#6680cc
    style SoC fill:#e8ffe8,stroke:#44aa44
    style Mem fill:#fff8e0,stroke:#cc9900
    style PCIe fill:#ffe8e8,stroke:#cc4444
```

### SoC Memory Map (Baseline)

```mermaid
block-beta
  columns 1
  block:addr["Address Space (MIPS32 kseg1 / kseg0)"]
    A["0xFFFF_FFFF"]:1
    B["0xC000_0000 — PCIe BAR0 loopback / DMA target (64 MB)"]:1
    C["0x8000_0000 — DDR data window\n256 MB Xilinx · 2 GB Altera"]:1
    D["0x1FC0_0000 — Boot ROM reset vector (64 KB)"]:1
    E["0x1000_0000 — Peripheral bus: UART · Timer · GPIO · IRQ (256 MB)"]:1
    F["0x0000_0000"]:1
  end
```

| Region | Base Address | Size | Owner |
|--------|-------------|------|-------|
| Boot ROM (kseg1 reset vector) | `0x1FC0_0000` | 64 KB | AHB decoder |
| Peripheral bus (UART, Timer, GPIO, IRQ) | `0x1000_0000` | 256 MB | `periph_top` |
| DDR data window | `0x8000_0000` | 256 MB (Xilinx) / 2 GB (Altera) | DDR arbiter |
| PCIe BAR0 (loopback / DMA target) | `0xC000_0000` | 64 MB | PCIe endpoint |

---

## 1. Unit Maturity Summary

The per-unit catalog (status, testbench, tests, description) now lives in the IP library README to keep this top-level document focused on SoC-level concerns. See [iadtm_ip/README.md](iadtm_ip/README.md#unit-maturity-summary) for the full table, plus per-family Category Maturity counts and the OpenROAD-flow synthesized size estimates.

<!-- moved on 2026-05-22; previous contents migrated verbatim, with link paths rewritten to be relative to iadtm_ip/ -->

---

## 2. Suggested Work Order

1. ~~**Implement `wishbone/wishbone_generic_master` RTL body**~~ — ✅ done in Rev 0.21. Wishbone B4 pipelined master with AXI4-Lite slave request interface; 4-state FSM, auto-retry on `rty_i`, `err_i` → SLVERR. TB exercises 8 directed scenarios with a programmable WB slave model.
2. **CPU exception infrastructure** — Status/Cause/EPC architectural semantics, exception vector dispatch, ERET; unblocks TLB-miss handling, SYSCALL/BREAK, and timer interrupts (see `cpu/mips32_1/README.md` Known Issues).
3. **Multi-outstanding mode for `wishbone_generic_master`** — current implementation is single-outstanding; pipelined throughput is limited. Add a small transaction-ID FIFO between REQ and RSP states so STB can launch while WAIT is pending.

---

## 3. SoC Feature Addition Roadmap

This section tracks where features **can and should be added** for the 4-core MIPS SoC prototype, ordered by prototype phase and implementation risk. Each entry links to the primary file(s) to modify.

### Phase 2 — Should-Have (Full SoC Functionality)

| Priority | Feature | Primary File(s) | Why | Effort | Risk | Status |
|----------|---------|----------------|-----|--------|------|--------|
| 8 | **GPIO exposure to package pins** | Both `fpga_top.sv`; XDC/QSF pin files | `gpio_in` tied to 0; no debug I/O | ~3 h | Low | ❌ |

### Phase 3 — Deferred Features (Post Bring-Up)

| Feature | Primary File(s) / Location | Dependency | Status |
|---------|---------------------------|------------|--------|
| **Ethernet MAC RX path** | `iadtm_ip/units/ethernet/hdl/ethernet_mac.sv` (L180–250) | Phase 2 complete; PHY link up | ❌ |
| **SHA-256/HMAC top-level wiring** | `iadtm_ip/units/crypto/units/sha256_hmac/hdl/sha256_hmac.sv` | Submodules present; need port connections | ❌ |
| **CRC-32 engine** | `iadtm_ip/units/crypto/units/crc/hdl/crc.sv` | Standalone; unblock Ethernet FCS first | ❌ |
| **ECC math engine** (NIST P-256 field arithmetic) | `iadtm_ip/units/crypto/units/ecc_math_engine/hdl/` | SHA-256 complete first | ❌ |
| **VGA pixel RAM body** | `iadtm_ip/units/display/vga/hdl/vga_pixel_ram.sv` (L35–56) | dual-port BRAM instantiation | ❌ |
| **VGA controller + sync counters** | `iadtm_ip/units/display/vga/hdl/vga_controller.sv`, `vga_syn_counters.sv` | Pixel RAM first | ❌ |
| **HDMI TMDS 10:1 serializer** | `iadtm_ip/units/display/hdmi/hdl/hdmi.sv` (L150–200) | Vendor OSERDESE2 / ALTLVDS_TX | ❌ |
| **DisplayPort link training** | `iadtm_ip/units/display/display_port/hdl/display_port.sv` | Highly complex; defer to Phase 4 | ❌ |
| **Avalon-MM slave + AXI→Avalon bridge** | `iadtm_ip/units/avalon/` (new HDL) | Required for full Altera peripheral flexibility | ❌ |
| **Floating-point IEEE 754 full compliance** | `iadtm_ip/units/math/floating_point/` | Phase 1 hardening done first | ❌ |

---

## 4. FPGA Build Results

Status key: ✅ Complete &nbsp;|&nbsp; 🔧 Partial &nbsp;|&nbsp; ❌ Not started

### Xilinx — XC7K70T (Vivado 2023.2)

**Device:** `xc7k70tfbg676-1` &nbsp;|&nbsp; **Host:** alm8compute &nbsp;|&nbsp; **Build date:** 2026-05-08

#### Integration Checklist

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 9 | LED heartbeat + DDR/PCIe/CPU status | `fpga_top.sv` | 🔧 | Basic LEDs present; no CPU activity LED |
| 12 | Clean `make synth && make pnr && make bit` | `Makefile`, `build.tcl` | 🔧 | Flow exists; verify after HDL fixes |

#### Build Status

| Date | Result | Notes |
|---|---|---|
| 2026-05-09 | ✅ Pass | Rev 0.19: timing closed at 100 MHz. WNS=+0.015 ns, 0 failing. Bitstream generation in progress. |

#### Utilization Summary

> Numbers from placed implementation (`fpga_top_utilization_placed.rpt`).

| Resource | Used | Available | % Used | Notes |
|---|---|---|---|---|
| Slice LUTs | 21,500 | 41,000 | 52.4% | |
| Slice Registers (FFs) | 14,196 | 82,000 | 17.3% | |
| Block RAM Tile | 8 | 135 | 5.9% | |
| DSP48E1 | 10 | 240 | 4.2% | |
| Bonded IOB | 89 | 300 | 29.7% | |
| MMCME2_ADV | 2 | 6 | 33.3% | cpu_mmcm + MIG |
| PLLE2_ADV | 1 | 6 | 16.7% | MIG DDR2 PLL |
| BUFGCTRL | 4 | 32 | 12.5% | |

#### Timing Summary

> From post-route phys_opt report (`fpga_top_timing_summary_postroute_physopt.rpt`), Rev 0.19 (2026-05-09).

| Clock Domain | Period | WNS (ns) | TNS (ns) | Failing | Status |
|---|---|---|---|---|---|
| `pcie_refclk` (100 MHz) | 10.0 ns | +8.828 | 0 | 0 | ✅ Met |
| `sys_clk_200m` (200 MHz) | 5.0 ns | +3.899 | 0 | 0 | ✅ Met |
| `cpu_clk` (100 MHz) | 10.0 ns | +0.015 | 0 | 0 | ✅ Met |
| DDR PHY (`iserdes_clkdiv`, 100 MHz) | 10.0 ns | +8.234 | 0 | 0 | ✅ Met |
| `clk_pll_i` → `cpu_clk` (CDC) | — | +2.961 | 0 | 0 | ✅ Met |
| `cpu_clk` → `clk_pll_i` (CDC) | — | +4.901 | 0 | 0 | ✅ Met |

#### Remaining Issues

| Severity | Issue |
|---|---|
| Medium | PCIe AXI-S → `cpu_clk` data CDC deferred to Phase 2 |
| Low | No CPU activity LED (checklist item 9) |

---

### Altera — Arria 10 GX 1150 (Quartus Prime Pro 24.1std)

**Device:** `10AX115S2F45I1SG` (F45 BGA, 1517 pins, −1 speed grade) &nbsp;|&nbsp; **Board:** DK-DEV-10AX115ES &nbsp;|&nbsp; **Host:** alm8compute

#### Board Features (DK-DEV-10AX115ES)

| Feature | Details |
|---|---|
| FPGA | Arria 10 GX 1150 — largest Arria 10 GX; 1.15M ALMs, 53 Mb M20K |
| DDR4 | 2 GB on-board (x64, 128-bit Avalon-MM via EMI IP) |
| PCIe | Gen2 ×4 edge connector; Hard IP Gen2/Gen3 capable |
| FMC HPC | J5 — 400-pin VITA 57.1; 4× transceiver lanes + full LA/HA/HB LVDS banks |
| FMC LPC | J6 — 160-pin VITA 57.1; LVDS only, no transceivers |
| QSFP | 4× 10G optical (separate from FMC) |
| JTAG | USB Blaster II on-board |
| Reference clock | 100 MHz oscillator (I_CLK_100MHZ), 100 MHz PCIe refclk differential pair |

#### FMC Expansion Options

| Card | Connector | Notes |
|---|---|---|
| Opsero Ethernet FMC (quad 1GbE) | HPC | Open-source reference design; 88E1111 PHYs |
| Numato Ethernet FMC | LPC or HPC | Cheaper alternative; same PHY |
| Analog Devices AD-FMCDAQ2-EBZ | HPC | 1 GSPS DAC + ADC; JESD204B |
| Analog Devices FMCOMMS series | HPC | AD9361 RF transceiver cards |
| HiTech Global FMC-SFP / FMC-SFP+ | HPC | Quad SFP or SFP+ via GTX lanes |
| HiTech Global FMC-PCIe | HPC | PCIe Gen2 ×4 via FMC transceiver lanes |

#### Integration Checklist

| # | Item | File | Status | Notes |
|---|------|------|--------|---------|
| 1 | IP generation: `cpu_pll_0`, `ddr4_0`, `pcie_0` | `ip/` | ❌ | Requires Quartus Prime Pro license |
| 2 | Pin location assignments | `syn/fpga_top.qsf` | ❌ | Needs DK-DEV-10AX115ES schematic / user guide |
| 3 | Quartus Prime Pro 24.x license | License server | ❌ | Current server (1702@alm8compute) has Microchip/Actel only |
| 4 | UART TX/RX pin assignment | `syn/fpga_top.qsf` | ❌ | Port present in top-level; QSF pin TBD |
| 5 | DDR4 IO standard assignments | `syn/fpga_top.qsf` | 🔧 | POD12/SSTL-12 standards set; pin locations TBD |
| 9 | LED heartbeat + DDR/PCIe/CPU status | `hdl/fpga_top.sv` | 🔧 | 4× LEDs driven; no CPU activity LED |
| 12 | Clean `make bit` | `Makefile` | ❌ | Blocked on license + IP generation |

#### Build Status

| Date | Result | Notes |
|---|---|---|
| 2026-05-09 | ❌ License error | Quartus 24.1std: `Error (292027)` — license server has no Intel Quartus features (Microchip/Actel only) |
| 2026-05-09 | ❌ Wrong version | Quartus 18.0 Standard: `Error (125094)` — Arria 10 GX family not supported in 18.0 Standard |

#### Utilization Summary

> Not yet available — synthesis blocked on license.

#### Timing Summary

> Not yet available — synthesis blocked on license.

#### Remaining Issues

| Severity | Issue |
|---|---|
| Critical | No Quartus Prime Pro license on license server `1702@alm8compute`. Options: (a) Intel web license from licensing.intel.com (node-locked, free for eligible), (b) Quartus Prime Pro 23.4 evaluation (60-day trial), (c) retarget to Arria V GX / Cyclone 10 GX (supported by Quartus 18.0 Standard) |
| High | IP not generated: `cpu_pll_0` (altera_pll), `ddr4_0` (External Memory Interface), `pcie_0` (Hard IP for PCIe) — requires Platform Designer in licensed Quartus Pro |
| High | Pin location assignments missing — all `set_location_assignment` entries commented out in QSF; need DK-DEV-10AX115ES User Guide (UG-1159) pin table |
| Medium | DDR4 Avalon-MM bridge path (`ddr_local_async_bridge`) CDC false paths need review once DDR4 EMI IP clock frequency is confirmed |

---

## Revision History

| Rev | Date | Commit | Author | Summary | Scope |
| --- | --- | --- | --- | --- | --- |
| 0.1 | 2026-05-01 | `e43cdde` | — | Initial master work-tracking baseline; P0 compile errors catalogued | All units |
| 0.2 | 2026-05-01 | `e43cdde` | — | Added 4-core MIPS SoC prototype roadmap; board integration checklists for Xilinx XCK70T and Altera EP4CGX75; feature-addition priority matrix | `README.md`, SoC plan |
| 0.3 | 2026-05-04 | `502608d` | — | Add `questa_all` simulation target to 28 unit Makefiles | All unit Makefiles |
| 0.4 | 2026-05-04 | `502608d` | — | Fix CRLF corruption in shell scripts; enforce `eol=lf` in `.gitattributes` for build infrastructure; mark `check_sanity.sh` / `check_unit_contract.sh` executable | `.gitattributes`, `tools/*.sh`, `iadtm_ip/Makefile` |
| 0.5 | 2026-05-05 | `22b4cb3` | — | `mips32_1` CPU subsystem expansion: 16-entry MIPS32 MMU (`memory_management_unit`) with full UVM agent and TLBWI/TLBWR via CP0; `u_immu`/`u_dmmu` instantiated in top-level; CP0/CP1/MMU passive UVM agents in `mips32_1_tb`; CP1 gains FCSR/FIR control-register support (CFC1/CTC1); IEEE 754 SP `floating_point` IP added on the `fixed_point` library and integrated into CP1; instruction-fetch PC/HADDR drift fixed; predictor PC model simplified | `cpu/mips32_1/*`, `math/floating_point/*` |
| 0.6 | 2026-05-06 | `22b4cb3` | — | Priority 4 verification coverage normalization: directed testbenches added for `hand_shake_synchronizer`, `vga_syn_counters` (640×480 timing), `wishbone_arbiter`, and `ethernet_mac` (standalone, bypasses broken UVM HVL); `shift_register.sv` stray `);` removed; per-unit verification status table with L0/L1/L2 levels | `iadtm_ip/README.md`, four new `*_tb.sv`, `shift_register.sv` |
| 0.7 | 2026-05-06 | `22b4cb3` | — | `mips32_1` Rev 4.8: CP0 migrated to MIPS32r2 8-bit `{rd[4:0], sel[2:0]}` addressing with sparse named-field register file; per-core `CORE_ID` parameter wired to read-only `EBase[CPUNum]` and overridden per generate-loop core in `mips32_1x2`; CP0 HVL stack widened end-to-end (interface, tb, sequence_item, predictor `[0:255]`); predictor models DUT reset values (Status[BEV]=1, Random[13:8]=N-1) and EBase write mask; inline SVA for the EBase[CPUNum] read-only contract | `cpu/mips32_1/coprocessor_0/*`, `cpu/mips32_1x2/hdl/mips32_1x2.sv` |
| 0.8 | 2026-05-07 | `4b2fc84` | — | Directed testbenches created for all 10 units missing HVL coverage: `avalon_memory_mapped_tb.sv`, `avalon_stream_tb.sv`, `avalon_memory_mapped_traffic_generator_tb.sv`, `gpio_controller_tb.sv` (axim_gpio), `sram_memory_interface_tb.sv` (axim_sram), `wishbone_generic_master_tb.sv`, `crc_tb.sv` (CRC-32 NIST vector `0xCBF43926`), `sha256_hmac_tb.sv` (NIST SHA-256 empty + "abc" vectors), `performance_counter_tb.sv` (dual-clock CDC, `EPOCH_LIMIT=100`), `mips32_1x2_tb.sv` (3-port AHB slave models, boot/fetch/stall tests); `avalon_memory_mapped/hvl/` cleaned — Intel-copyright BFM directory and unresolvable UVM interface removed | `iadtm_ip/units/` (10 new `*_tb.sv`) |
| 0.9 | 2026-05-07 | `4b2fc84` | — | Directed testbenches added for `ahb/periph_top` (`periph_top_tb.sv`: AHB write/read, GPIO, UART_DIV, Timer IRQ) and all four `math/floating_point` sub-modules (`floating_point_add_subtract_tb.sv`, `floating_point_compare_tb.sv`, `floating_point_divide_tb.sv`, `floating_point_multiply_tb.sv`; IEEE 754 SP special-case coverage including NaN/Inf/zero); Section 2 audited — 14 units previously listed as missing TBs were confirmed to already have substantive testbenches | `iadtm_ip/units/ahb/periph_top/hvl/`, `iadtm_ip/units/math/floating_point/*/hvl/` |
| 0.10 | 2026-05-07 | `3fb904f` | — | Phase 1 bring-up items 1–4 and 6 complete: MIPS32 reset vector mapped to `0x1FC0_0000`; `boot_rom_ahb` + UART-banner firmware added; UART TX/RX promoted to top-level ports on both FPGAs; `uart0_irq` wired in `periph_top`; 2-FF PCIe and CPU reset synchronisers inserted; all 7 `behavioral_unary_*.sv` reduction operators implemented; 15 directed testbenches added (Rev 0.8/0.9 TB audit) | `iadtm_ip/units/cpu/mips32_1x2/hdl/`, `iadtm_ip/units/ahb/periph_top/hdl/`, both `fpga_top.sv`, `basic_combinational_logic/unary/hdl/` |
| 0.11 | 2026-05-08 | `634d7b6` | — | Phase 1 fully complete — DDR Port 1 stress-validation TBs added for both FPGA targets: `ddr_arb_tb.sv` (Xilinx, 21 directed tests: all 8 word_sel lanes write/read, round-robin, flow-control stalls, back-to-back) and `ddr_arb_tb.sv` (Altera, 7 directed tests: both half-word positions write/read, round-robin, `avl_ready` stall, back-to-back); Phase 1 status → ✅ | `iadtm_fpga/Xilinx/XCK70T/hvl/ddr_arb_tb.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hvl/ddr_arb_tb.sv` |
| 0.12 | 2026-05-08 | `f5b47ba` | — | Section 3 axim unit debt — axim_uart and axim_spi TBs and RTL fixed: (1) `axim_uart_timing_generator.sv` duplicate-assignment bug fixed; (2) `axim_uart_transmitter.sv` five bugs fixed (dual-driver `enable_posi`, 1-bit `data_count_r` widened to 3-bit, decrement used input instead of register, TxD polarity inverted, missing `always@*` defaults); (3) `axim_uart_parallel_to_serial.sv` `parallel_in_ready` stuck-at-0 fixed; (4) `axim_uart_tb.sv` fully rewritten — self-checking transmitter TX path TB, 6 directed tests, samples TxD at mid-bit to verify 8N1 framing; (5) `axim_spi_master_tb.sv` upgraded — MOSI shift-register capture, deterministic MISO injection, 3 tests (WRITE, READ, back-to-back) | `iadtm_ip/units/axim/axim_uart/hdl/*.sv`, `iadtm_ip/units/axim/axim_uart/hvl/axim_uart_tb.sv`, `iadtm_ip/units/axim/axim_spi/hvl/axim_spi_master_tb.sv` |
| 0.13 | 2026-05-07 | `7713afc` | — | Board integration 6.1 (both targets): CPU clock decoupled from DDR PHY clock. Xilinx: `MMCME2_BASE` generates 100 MHz from 200 MHz board ref (VCO=1000 MHz); `cpu_rstn_sync` asserts on MMCM loss-of-lock, deasserts after MIG `init_calib_complete`; `ddr_arb` moved to `cpu_clk` domain. Altera: `altpll` generates 100 MHz from 27 MHz board ref (N=3, M=100, C=9, VCO=900 MHz); `r_cpu_rstn_sync` asserts on PLL loss-of-lock, deasserts after `w_ddr2_init_done`; existing `ddr_local_async_bridge` handles CPU↔DDR CDC | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` |
| 0.14 | 2026-05-08 | `7713afc` | — | Board integration 6.2 Xilinx (XCK70T): reset-synchronizer audit — all three clock domains verified: `cpu_rstn_sync[1:0]` (cpu_clk, 2-FF, asserts negedge cpu_mmcm_locked); `pcie_rstn_sync[1:0]` (pcie_user_clk, 2-FF, asserts posedge pcie_user_reset); `mig_ui_clk_sync_rst` from MIG IP (no user logic in mig_ui_clk domain). Reset architecture summary comment added to `fpga_top.sv`. PCIe AXI-S → cpu_clk data CDC noted as Phase 2. | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv` |
| 0.15 | 2026-05-08 | `7713afc` | — | Board integration 6.8 Xilinx (XCK70T): PCIe BAR0 scratchpad loopback. New `pcie_bar0_loopback.sv`: 7-state AXI-S router; 256×32 on-chip scratchpad (RAMB18); intercepts MRd32/MWr32 to BAR0 (0xFE00_0000, 4 KB); BAR0 MWr32 → write scratchpad (posted, no CplD); BAR0 MRd32 → 1-cycle read → 2-beat CplD; all other TLPs buffered and replayed to ddr_arb; loopback CplD has TX priority over ddr_arb. `fpga_top.sv`: 11 new `bar0_fwd_*`/`bar0_ddr_tx_*` wires; `u_bar0_lb` instance inserted; `u_ddr_arb` Port 2 rewired. | `iadtm_fpga/Xilinx/XCK70T/hdl/pcie_bar0_loopback.sv` (new), `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv` |
| 0.16 | 2026-05-08 | `7713afc` | — | Section 3 unit-maturity remediation: (1) `performance_counter` DUT rewritten — vendor IP (`synchronizer`, `altera_reset_synchronizer`) replaced with inline 2-FF CDC, `rtl_common.vh` dependency eliminated, `int`/`always_ff`/named-block/cast issues fixed; `performance_counter_tb.sv` rewritten iverilog-compatible, 7 PASS; Makefile + filelist created. (2) `fifo_to_bram` — UVM HVL replaced with directed `fifo_to_bram_tb.sv`, 15 PASS; filelist updated. (3) `axim_i2c` — `axim_i2_c_master.sv` fully rewritten: proper START/STOP I2C conditions, correct AXI4-Lite write/read handshake, iverilog-compatible; `axim_i2_c_master_tb.sv` rewritten, 9 PASS; Makefile + filelist created. (4) `avalon_memory_mapped`, `avalon_stream`, `ethernet_mac` — Makefiles and filelists added (previously missing); all three TBs verified passing. | `iadtm_ip/units/system_controller_unit/performance_counter/`, `iadtm_ip/units/fifo/fifo_to_bram/hvl/`, `iadtm_ip/units/axim/axim_i2c/` |
| 0.17 | 2026-05-08 | `f80df1b` | — | Phase 2 items 7, 9, 10, 11, 12 implemented: (7) Interrupt controller — `hw_irq[5:0]` port added to `coprocessor_0`, `mips32_1`, `mips32_1x2`; `cpu_irq[5:0]` output added to `periph_top` (combines `uart0_irq`+`timer0_irq`); both `fpga_top.sv` wired end-to-end; CP0 Cause[15:10] IP bits made hardware-driven read-only per MIPS32r2 spec. (9) PCIe BAR0 loopback Altera — `pcie_bar0_loopback_avst.sv` created (7-state AVST FSM, 256×32 on-chip scratchpad, SOP/EOP framing); Altera `fpga_top.sv` rewired Port 2 through loopback module. (10) Timer auto-reload + programmable baud rate — already implemented in `periph_top.sv` (`timer_ctrl_r[2]`=auto_reload, `UART_DIV` reg at 0x4C); README status updated. (11) DDR calibration watchdog — 27-bit watchdog added to both `fpga_top.sv`; `ddr_calib_fail_r` latches after ~1.34 s if `init_calib_complete`/`w_ddr2_init_done` never asserts; Xilinx `led_smd[4]` repurposed as DDR watchdog indicator. (12) AHB-to-APB bridge — `ahb_to_apb_bridge.sv` created in `iadtm_ip/units/apb/hdl/`; 3-state FSM (ST_IDLE→ST_SETUP→ST_ENABLE), HTRANS[1] qualification, PREADY stall loop, parametric ADDR_BITS/DATA_BITS. | `iadtm_ip/units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv`, `iadtm_ip/units/cpu/mips32_1/hdl/mips32_1.sv`, `iadtm_ip/units/cpu/mips32_1x2/hdl/mips32_1x2.sv`, `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv`, `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/pcie_bar0_loopback_avst.sv` (new), `iadtm_ip/units/apb/hdl/ahb_to_apb_bridge.sv` (new) |
| 0.18 | 2026-05-08 | `a83d940` | — | First full FPGA bitstream build attempt. Added 12 missing source files to both project files (QSF + XPR): `boot_rom_ahb.sv`, `memory_management_unit.sv`, FP sub-modules, cache controller sub-modules, PCIe loopback modules. Fixed 6 toolchain compatibility issues (see Section 7 Issues Log). Added area-optimization settings to QSF for EP4CGX75 device-fill resolution. Disabled incremental synthesis checkpoints in XPR. Section 7 (FPGA Build Results) added with timing/utilization placeholder tables. | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.qsf`, `iadtm_fpga/Xilinx/XCK70T/XCK70T.xpr`, `iadtm_fpga/Xilinx/XCK70T/build.tcl`, `iadtm_ip/units/math/floating_point/hdl/floating_point.sv`, `iadtm_ip/units/cpu/mips32_1/memory_management_unit/hdl/memory_management_unit.sv`, `iadtm_ip/units/cpu/mips32_1x2/hdl/boot_rom_ahb.sv`, `iadtm_ip/units/math/floating_point/add_subtract/hdl/floating_point_add_subtract.sv`, `README.md` |
| 0.18a | 2026-05-08 | `6f67826` | — | **DQS frequency fix**: Reduced DDR2 from 400 MT/s (200 MHz) to 266 MT/s (133.33 MHz) to comply with PCB DQS pin location limits on EP4CGX75 (device max 134.01 MHz at assigned pins Y8, Y10, T13, AA15, V22, …). Changes: ALTMEMPHY PLL ×16/÷3 (was ×8/÷1), c0 half-rate ×8/÷3 (66.67 MHz), c2 phase shift −1875 ps (was −1250 ps); SDC tCK 7.5 ns, tHP 3.375 ns, mimic_shift 3.75 ns; DQS_FREQUENCY attr 133.0 MHz; MEM_IF_CLK_PS 7500 ps. Critical Warning 165040 resolved. | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/ip/ddr2/ddr2_controller_phy_alt_mem_phy_pll.v`, `ddr2_controller_phy_ddr_timing.tcl`, `ddr2_controller_phy_alt_mem_phy.v`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` |
| 0.18b | 2026-05-08 | `6f67826` | — | **CDC verification fix**: resolved 3 issues in `ddr_local_async_bridge` Gray-pointer synchronizer chain. (1) Added Quartus `SYNCHRONIZER_IDENTIFICATION`, `PRESERVE_REGISTER`, and `DONT_MERGE_REGISTER` attributes to both stages of `fifo_asynchronous/hdl/two_stage_synchronizer.sv`; output now driven from a named `wire` to allow `altera_attribute` on the capture register. (2) Added `set_false_path` in `fpga_top.sdc` between CPU PLL-derived clock (`*u_cpu_pll*\|clk[0]`, 100 MHz) and DDR ALTMEMPHY clocks — TimeQuest treats PLL-derived clocks separately from the base `clk_27m`, so the existing false paths did not cover the `ddr_local_async_bridge` pointer crossings. (3) Fixed missing `drst_n` input port in canonical `basic_synchronous_logic/.../two_stage_synchronizer.sv` (referenced in `always` sensitivity list but not declared; compile error with `` `default_nettype none ``); fixed confusing stage naming (`din_r1`/`din_r2` were reversed). | `iadtm_ip/units/fifo/fifo_asynchronous/hdl/two_stage_synchronizer.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.sdc`, `iadtm_ip/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/hdl/two_stage_synchronizer.sv` |
| 0.18c | 2026-05-08 | `d2a95e1` | — | **FPU pipeline stall + Xilinx MCP**: `mips32_1.sv` stalls entire execute stage via `~cp1_ready` when FPU operation is in flight; Vivado XDC gains `set_multicycle_path -setup 11 -hold 10` on `fpr_reg` paths; Altera EP4CGX75 bitfile generated (assembler 0 errors); Altera timing WNS −193 ns on cpu_clk (FPU MCP missing — fixed in 0.18e). | `iadtm_ip/units/cpu/mips32_1/hdl/mips32_1.sv`, `iadtm_fpga/Xilinx/XCK70T/syn/fpga_top.xdc` |
| 0.18d | 2026-05-08 | `bbcb7f8` | — | **mips32_1x2 rename**: `mips32_1x4` → `mips32_1x2` everywhere (HDL, synthesis scripts, FPGA top-levels); `NUM_CORES` default 4 → 2 to fit EP4CGX75 capacity; `mips32_1x4.ys` → `mips32_1x2.ys`. | `iadtm_ip/units/cpu/mips32_1x2/`, both `fpga_top.sv`, `mips32_1x2.ys` |
| 0.18e | 2026-05-08 | `be48334` | — | **Altera SDC FPU MCP Round 2/3**: Diagnosed Round 1 failure (empty `-from` collection — launch reg `ex_fp_ft` lives in `mips32_1`, not `coprocessor_1`). Round 2: `-to {*coprocessor_1*fpr*}` improved WNS −227→−192 ns but `fcsr` paths uncovered. Round 3: `-from {*\|ex_fp_ft[*]} -to {*\|u_coprocessor_1\|*}` covered all CP1 outputs. Root cause (insufficient latency, internal path) found in build3 STA; fixed in 0.18f. | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.sdc` |
| 0.18f | 2026-05-08 | `be48334` | — | **FPU_LATENCY root-cause fix**: TimeQuest STA on build3 revealed the worst-case path is `fpr[31][27]→FPU→fpr[29][29]` — entirely *inside* `coprocessor_1`, with ~231 ns arrival time (dominated by the non-restoring divider). Prior MCP constraints only covered `ex_fp_ft→u_coprocessor_1`; the internal `fpr→FPU→fpr` feedback was unconstrained. Furthermore, even a correct `-setup 11` gives only 110 ns budget (< 231 ns). Fix: (1) `FPU_LATENCY` raised 11→25 (250 ns budget, ~19 ns margin); `fp_cyc` widened 4→5 bits; `FPU_LATENCY[3:0]` bit-slice removed. (2) Altera SDC: intra-`u_coprocessor_1` MCP added (`-setup 25 -hold 24`), `ex_fp_ft` MCP also updated to 25. (3) Xilinx XDC: `fpr_reg` MCP updated to 25; `ex_fp_ft_reg→u_coprocessor_1` MCP added. | `iadtm_ip/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.sdc`, `iadtm_fpga/Xilinx/XCK70T/syn/fpga_top.xdc` |
| 0.19 | 2026-05-09 | `e779260` | — | **Xilinx timing closure (Round 1):** Deep STA analysis identified three classes of false timing paths being checked at 1-cycle (10 ns) instead of their true multi-cycle windows. (1) `ex_mem_address_reg → gpr_reg` (21 levels, 12.5 ns): synthesis merges DMMU paddr path into wb_c_dat mux; path is false because gpr_reg CE=0 whenever ex_mem_read=1. (2) `tlb_vpn_reg → gpr_reg` (21 levels, 11.7 ns, post-route worst path): same root cause — TLB registers change only during TLBWI/TLBWR (ex_mem_read=0). (3) `clk_pll_i` CDC: MIG DDR2 PLLE2 clock was missing from `set_clock_groups`, generating 814 false violations at WNS≈−2.5 ns. Fixes applied: `MMCM CLKOUT0_DIVIDE_F` reverted 11→10 (100.000 MHz from 90.909 MHz); `create_generated_clock cpu_clk` updated to divide_by=10; `clk_pll_i` CDC violation eliminated (paths meet timing without explicit group); XDC `if`-statement bug fixed (XDC does not support Tcl `if` — replaced with plain `set_clock_groups`); MCP `-setup 4 -hold 3` added for both `ex_mem_address_reg` and `tlb_*_reg` → `gpr_reg` paths. Altera SDC received equivalent `ex_mem_address` → `gpr` MCP. Post-route result: cpu_clk WNS=−1.745 ns (was −97.9 ns in Rev 0.18c); pcie/DDR/200m pass; DMMU TLB MCP re-run in progress. | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Xilinx/XCK70T/syn/fpga_top.xdc`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.sdc` |
| 0.20 | 2026-05-09 | `be48334` | — | **Altera retarget to Arria 10 GX 1150:** Cyclone IV EP4CGX75 project retired. New project `iadtm_fpga/Altera/Arria10GX_10AX115/` targets DK-DEV-10AX115ES (10AX115S2F45I1SG, F45 1517-pin BGA). All HDL rewritten: `fpga_top.sv` (128-bit Avalon-MM/ST, DDR4 EMI, PCIe Gen2 x4 differential, 4-core MIPS, `altera_pll`), `pcie_bar0_loopback_avst.sv` (128-bit single-beat, qsel scratchpad), `ddr_arb.sv` (16-bit byteenable, 27-bit avl_address, 4-quarter 32-bit mux). QSF device `10AX115S2F45I1SG`, SDC Arria 10 constraints, Makefile points to Quartus 24.1std `linux64/`. IP placeholders: `cpu_pll_0`, `ddr4_0`, `pcie_0` (require Quartus Prime Pro license to generate). `ddr_arb_tb.sv` updated for 128-bit (9 tests, T01–T09 all 4 qsel quarters). Legacy Cyclone IV IPs (PLL/DDR2/PCIe), syn artifacts, board docs, Windows sw/ driver removed. | `iadtm_fpga/Altera/Arria10GX_10AX115/` (new); `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/` (removed) |
| 0.21 | 2026-05-14 | `25bc523` | KDG | **`basic_combinational_logic/unary` UVM env + docs cleanup:** new full UVM verification environment for the 7 behavioral unary reduction operators (interface, config, sequence_item, sequence, sequencer, driver, monitor, scoreboard with `&/~&/|/~|/^/~^` reference model, agent, environment, pkg, top tb). Root and unary READMEs gained a Commit column on every revision row and were moved to bottom of the document. | `iadtm_ip/units/basic_combinational_logic/unary/`, `README.md`, `iadtm_ip/units/basic_combinational_logic/unary/README.md` |
| 0.22 | 2026-05-14 | _pending_ | KDG | **`wishbone_generic_master` v2.0:** RTL body implemented — Wishbone B4 pipelined master with AXI4-Lite slave request interface. 4-state FSM (IDLE/REQ/WAIT/RSP), single-outstanding, auto-retry on `rty_i`, `err_i` → SLVERR. Fixed pre-existing `tagc_o` direction bug; added separate address-width parameter `A`. TB rewritten with programmable WB B4 slave model and 8 directed tests (write/read/stall/deferred-ack/err/rty/back-to-back/high-addr). Root README §2.1 closed out. | `iadtm_ip/units/wishbone/wishbone_generic_master/hdl/`, `.../hvl/`, `.../README.md`, `README.md` |

> **How to update:** Add one row per commit-batch or milestone. The Commit column should reference the short SHA of the implementing commit; for batched README rewrites, point at the README-update commit and note the underlying implementation SHA in the Summary.

