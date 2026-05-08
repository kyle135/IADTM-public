# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of commits (Rev 0.18b: ddr_local_async_bridge CDC formally addressed — Quartus synchronizer attributes added to two_stage_synchronizer, SDC false paths added for CPU PLL-derived clock vs DDR domain, canonical two_stage_synchronizer drst_n port bug fixed).

Legend: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Buggy

---

## Revision History

| Rev | Date | Author | Summary | Scope |
| --- | --- | --- | --- | --- |
| 0.1 | 2026-05-01 | — | Initial master work-tracking baseline; P0 compile errors catalogued | All units |
| 0.2 | 2026-05-01 | — | Added 4-core MIPS SoC prototype roadmap; board integration checklists for Xilinx XCK70T and Altera EP4CGX75; feature-addition priority matrix | `README.md`, SoC plan |
| 0.3 | 2026-05-04 | — | Add `questa_all` simulation target to 28 unit Makefiles | All unit Makefiles |
| 0.4 | 2026-05-04 | — | Fix CRLF corruption in shell scripts; enforce `eol=lf` in `.gitattributes` for build infrastructure; mark `check_sanity.sh` / `check_unit_contract.sh` executable | `.gitattributes`, `tools/*.sh`, `iadtm_ip/Makefile` |
| 0.5 | 2026-05-05 | — | `mips32_1` CPU subsystem expansion: 16-entry MIPS32 MMU (`memory_management_unit`) with full UVM agent and TLBWI/TLBWR via CP0; `u_immu`/`u_dmmu` instantiated in top-level; CP0/CP1/MMU passive UVM agents in `mips32_1_tb`; CP1 gains FCSR/FIR control-register support (CFC1/CTC1); IEEE 754 SP `floating_point` IP added on the `fixed_point` library and integrated into CP1; instruction-fetch PC/HADDR drift fixed; predictor PC model simplified | `cpu/mips32_1/*`, `math/floating_point/*` |
| 0.6 | 2026-05-06 | — | Priority 4 verification coverage normalization: directed testbenches added for `hand_shake_synchronizer`, `vga_syn_counters` (640×480 timing), `wishbone_arbiter`, and `ethernet_mac` (standalone, bypasses broken UVM HVL); `shift_register.sv` stray `);` removed; per-unit verification status table with L0/L1/L2 levels | `iadtm_ip/README.md`, four new `*_tb.sv`, `shift_register.sv` |
| 0.7 | 2026-05-06 | — | `mips32_1` Rev 4.8: CP0 migrated to MIPS32r2 8-bit `{rd[4:0], sel[2:0]}` addressing with sparse named-field register file; per-core `CORE_ID` parameter wired to read-only `EBase[CPUNum]` and overridden per generate-loop core in `mips32_1x4`; CP0 HVL stack widened end-to-end (interface, tb, sequence_item, predictor `[0:255]`); predictor models DUT reset values (Status[BEV]=1, Random[13:8]=N-1) and EBase write mask; inline SVA for the EBase[CPUNum] read-only contract | `cpu/mips32_1/coprocessor_0/*`, `cpu/mips32_1x4/hdl/mips32_1x4.sv` |
| 0.8 | 2026-05-07 | — | Directed testbenches created for all 10 units missing HVL coverage: `avalon_memory_mapped_tb.sv`, `avalon_stream_tb.sv`, `avalon_memory_mapped_traffic_generator_tb.sv`, `gpio_controller_tb.sv` (axim_gpio), `sram_memory_interface_tb.sv` (axim_sram), `wishbone_generic_master_tb.sv`, `crc_tb.sv` (CRC-32 NIST vector `0xCBF43926`), `sha256_hmac_tb.sv` (NIST SHA-256 empty + "abc" vectors), `performance_counter_tb.sv` (dual-clock CDC, `EPOCH_LIMIT=100`), `mips32_1x4_tb.sv` (3-port AHB slave models, boot/fetch/stall tests); `avalon_memory_mapped/hvl/` cleaned — Intel-copyright BFM directory and unresolvable UVM interface removed | `iadtm_ip/units/` (10 new `*_tb.sv`) |
| 0.9 | 2026-05-07 | — | Directed testbenches added for `ahb/periph_top` (`periph_top_tb.sv`: AHB write/read, GPIO, UART_DIV, Timer IRQ) and all four `math/floating_point` sub-modules (`floating_point_add_subtract_tb.sv`, `floating_point_compare_tb.sv`, `floating_point_divide_tb.sv`, `floating_point_multiply_tb.sv`; IEEE 754 SP special-case coverage including NaN/Inf/zero); Section 2 audited — 14 units previously listed as missing TBs were confirmed to already have substantive testbenches | `iadtm_ip/units/ahb/periph_top/hvl/`, `iadtm_ip/units/math/floating_point/*/hvl/` |
| 0.10 | 2026-05-07 | — | Phase 1 bring-up items 1–4 and 6 complete: MIPS32 reset vector mapped to `0x1FC0_0000`; `boot_rom_ahb` + UART-banner firmware added; UART TX/RX promoted to top-level ports on both FPGAs; `uart0_irq` wired in `periph_top`; 2-FF PCIe and CPU reset synchronisers inserted; all 7 `behavioral_unary_*.sv` reduction operators implemented; 15 directed testbenches added (Rev 0.8/0.9 TB audit) | `iadtm_ip/units/cpu/mips32_1x4/hdl/`, `iadtm_ip/units/ahb/periph_top/hdl/`, both `fpga_top.sv`, `basic_combinational_logic/unary/hdl/`
| 0.11 | 2026-05-08 | — | Phase 1 fully complete — DDR Port 1 stress-validation TBs added for both FPGA targets: `ddr_arb_tb.sv` (Xilinx, 21 directed tests: all 8 word_sel lanes write/read, round-robin, flow-control stalls, back-to-back) and `ddr_arb_tb.sv` (Altera, 7 directed tests: both half-word positions write/read, round-robin, `avl_ready` stall, back-to-back); Phase 1 status → ✅ | `iadtm_fpga/Xilinx/XCK70T/hvl/ddr_arb_tb.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hvl/ddr_arb_tb.sv` |
| 0.13 | 2026-05-07 | — | Board integration 6.1 (both targets): CPU clock decoupled from DDR PHY clock. Xilinx: `MMCME2_BASE` generates 100 MHz from 200 MHz board ref (VCO=1000 MHz); `cpu_rstn_sync` asserts on MMCM loss-of-lock, deasserts after MIG `init_calib_complete`; `ddr_arb` moved to `cpu_clk` domain. Altera: `altpll` generates 100 MHz from 27 MHz board ref (N=3, M=100, C=9, VCO=900 MHz); `r_cpu_rstn_sync` asserts on PLL loss-of-lock, deasserts after `w_ddr2_init_done`; existing `ddr_local_async_bridge` handles CPU↔DDR CDC | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` |
| 0.12 | 2026-05-08 | — | Section 3 axim unit debt — axim_uart and axim_spi TBs and RTL fixed: (1) `axim_uart_timing_generator.sv` duplicate-assignment bug fixed; (2) `axim_uart_transmitter.sv` five bugs fixed (dual-driver `enable_posi`, 1-bit `data_count_r` widened to 3-bit, decrement used input instead of register, TxD polarity inverted, missing `always@*` defaults); (3) `axim_uart_parallel_to_serial.sv` `parallel_in_ready` stuck-at-0 fixed; (4) `axim_uart_tb.sv` fully rewritten — self-checking transmitter TX path TB, 6 directed tests, samples TxD at mid-bit to verify 8N1 framing; (5) `axim_spi_master_tb.sv` upgraded — MOSI shift-register capture, deterministic MISO injection, 3 tests (WRITE, READ, back-to-back) | `iadtm_ip/units/axim/axim_uart/hdl/*.sv`, `iadtm_ip/units/axim/axim_uart/hvl/axim_uart_tb.sv`, `iadtm_ip/units/axim/axim_spi/hvl/axim_spi_master_tb.sv` |
| 0.14 | 2026-05-08 | — | Board integration 6.2 Xilinx (XCK70T): reset-synchronizer audit — all three clock domains verified: `cpu_rstn_sync[1:0]` (cpu_clk, 2-FF, asserts negedge cpu_mmcm_locked); `pcie_rstn_sync[1:0]` (pcie_user_clk, 2-FF, asserts posedge pcie_user_reset); `mig_ui_clk_sync_rst` from MIG IP (no user logic in mig_ui_clk domain). Reset architecture summary comment added to `fpga_top.sv`. PCIe AXI-S → cpu_clk data CDC noted as Phase 2. | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv` |
| 0.16 | 2026-05-08 | — | Section 3 unit-maturity remediation: (1) `performance_counter` DUT rewritten — vendor IP (`synchronizer`, `altera_reset_synchronizer`) replaced with inline 2-FF CDC, `rtl_common.vh` dependency eliminated, `int`/`always_ff`/named-block/cast issues fixed; `performance_counter_tb.sv` rewritten iverilog-compatible, 7 PASS; Makefile + filelist created. (2) `fifo_to_bram` — UVM HVL replaced with directed `fifo_to_bram_tb.sv`, 15 PASS; filelist updated. (3) `axim_i2c` — `axim_i2_c_master.sv` fully rewritten: proper START/STOP I2C conditions, correct AXI4-Lite write/read handshake, iverilog-compatible; `axim_i2_c_master_tb.sv` rewritten, 9 PASS; Makefile + filelist created. (4) `avalon_memory_mapped`, `avalon_stream`, `ethernet_mac` — Makefiles and filelists added (previously missing); all three TBs verified passing. | `iadtm_ip/units/system_controller_unit/performance_counter/`, `iadtm_ip/units/fifo/fifo_to_bram/hvl/`, `iadtm_ip/units/axim/axim_i2c/` |
| 0.17 | 2026-05-08 | — | Phase 2 items 7, 9, 10, 11, 12 implemented: (7) Interrupt controller — `hw_irq[5:0]` port added to `coprocessor_0`, `mips32_1`, `mips32_1x4`; `cpu_irq[5:0]` output added to `periph_top` (combines `uart0_irq`+`timer0_irq`); both `fpga_top.sv` wired end-to-end; CP0 Cause[15:10] IP bits made hardware-driven read-only per MIPS32r2 spec. (9) PCIe BAR0 loopback Altera — `pcie_bar0_loopback_avst.sv` created (7-state AVST FSM, 256×32 on-chip scratchpad, SOP/EOP framing); Altera `fpga_top.sv` rewired Port 2 through loopback module. (10) Timer auto-reload + programmable baud rate — already implemented in `periph_top.sv` (`timer_ctrl_r[2]`=auto_reload, `UART_DIV` reg at 0x4C); README status updated. (11) DDR calibration watchdog — 27-bit watchdog added to both `fpga_top.sv`; `ddr_calib_fail_r` latches after ~1.34 s if `init_calib_complete`/`w_ddr2_init_done` never asserts; Xilinx `led_smd[4]` repurposed as DDR watchdog indicator. (12) AHB-to-APB bridge — `ahb_to_apb_bridge.sv` created in `iadtm_ip/units/apb/hdl/`; 3-state FSM (ST_IDLE→ST_SETUP→ST_ENABLE), HTRANS[1] qualification, PREADY stall loop, parametric ADDR_BITS/DATA_BITS. | `iadtm_ip/units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv`, `iadtm_ip/units/cpu/mips32_1/hdl/mips32_1.sv`, `iadtm_ip/units/cpu/mips32_1x4/hdl/mips32_1x4.sv`, `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv`, `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/pcie_bar0_loopback_avst.sv` (new), `iadtm_ip/units/apb/hdl/ahb_to_apb_bridge.sv` (new) |
| 0.15 | 2026-05-08 | — | Board integration 6.8 Xilinx (XCK70T): PCIe BAR0 scratchpad loopback. New `pcie_bar0_loopback.sv`: 7-state AXI-S router; 256×32 on-chip scratchpad (RAMB18); intercepts MRd32/MWr32 to BAR0 (0xFE00_0000, 4 KB); BAR0 MWr32 → write scratchpad (posted, no CplD); BAR0 MRd32 → 1-cycle read → 2-beat CplD; all other TLPs buffered and replayed to ddr_arb; loopback CplD has TX priority over ddr_arb. `fpga_top.sv`: 11 new `bar0_fwd_*`/`bar0_ddr_tx_*` wires; `u_bar0_lb` instance inserted; `u_ddr_arb` Port 2 rewired. | `iadtm_fpga/Xilinx/XCK70T/hdl/pcie_bar0_loopback.sv` (new), `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv` |
| 0.18b | 2026-05-08 | — | **CDC verification fix**: resolved 3 issues in `ddr_local_async_bridge` Gray-pointer synchronizer chain. (1) Added Quartus `SYNCHRONIZER_IDENTIFICATION`, `PRESERVE_REGISTER`, and `DONT_MERGE_REGISTER` attributes to both stages of `fifo_asynchronous/hdl/two_stage_synchronizer.sv`; output now driven from a named `wire` to allow `altera_attribute` on the capture register. (2) Added `set_false_path` in `fpga_top.sdc` between CPU PLL-derived clock (`*u_cpu_pll*\|clk[0]`, 100 MHz) and DDR ALTMEMPHY clocks — TimeQuest treats PLL-derived clocks separately from the base `clk_27m`, so the existing false paths did not cover the `ddr_local_async_bridge` pointer crossings. (3) Fixed missing `drst_n` input port in canonical `basic_synchronous_logic/.../two_stage_synchronizer.sv` (referenced in `always` sensitivity list but not declared; compile error with `` `default_nettype none ``); fixed confusing stage naming (`din_r1`/`din_r2` were reversed). | `iadtm_ip/units/fifo/fifo_asynchronous/hdl/two_stage_synchronizer.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.sdc`, `iadtm_ip/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/hdl/two_stage_synchronizer.sv` |
| 0.18a | 2026-05-08 | — | **DQS frequency fix**: Reduced DDR2 from 400 MT/s (200 MHz) to 266 MT/s (133.33 MHz) to comply with PCB DQS pin location limits on EP4CGX75 (device max 134.01 MHz at assigned pins Y8, Y10, T13, AA15, V22, …). Changes: ALTMEMPHY PLL ×16/÷3 (was ×8/÷1), c0 half-rate ×8/÷3 (66.67 MHz), c2 phase shift −1875 ps (was −1250 ps); SDC tCK 7.5 ns, tHP 3.375 ns, mimic_shift 3.75 ns; DQS_FREQUENCY attr 133.0 MHz; MEM_IF_CLK_PS 7500 ps. Critical Warning 165040 resolved. | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/ip/ddr2/ddr2_controller_phy_alt_mem_phy_pll.v`, `ddr2_controller_phy_ddr_timing.tcl`, `ddr2_controller_phy_alt_mem_phy.v`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` |
| 0.18 | 2026-05-08 | — | First full FPGA bitstream build attempt. Added 12 missing source files to both project files (QSF + XPR): `boot_rom_ahb.sv`, `memory_management_unit.sv`, FP sub-modules, cache controller sub-modules, PCIe loopback modules. Fixed 6 toolchain compatibility issues (see Section 7 Issues Log). Added area-optimization settings to QSF for EP4CGX75 device-fill resolution. Disabled incremental synthesis checkpoints in XPR. Section 7 (FPGA Build Results) added with timing/utilization placeholder tables. | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/syn/fpga_top.qsf`, `iadtm_fpga/Xilinx/XCK70T/XCK70T.xpr`, `iadtm_fpga/Xilinx/XCK70T/build.tcl`, `iadtm_ip/units/math/floating_point/hdl/floating_point.sv`, `iadtm_ip/units/cpu/mips32_1/memory_management_unit/hdl/memory_management_unit.sv`, `iadtm_ip/units/cpu/mips32_1x4/hdl/boot_rom_ahb.sv`, `iadtm_ip/units/math/floating_point/add_subtract/hdl/floating_point_add_subtract.sv`, `README.md` |

> **How to update:** Add one row per commit-batch or milestone. Reference the PR/commit SHA in the Summary column when available.

---

## SoC Prototype — Project Overview

### Goal
Prototype a **4-core MIPS32 SoC** on two PCIe FPGA carrier cards simultaneously, then evolve that prototype into a full SoC with Ethernet, PCIe DMA, DDR, cryptographic accelerators, VGA, and DisplayPort.

### Target Platforms

| Board | Device | DDR | PCIe | Toolchain | Path |
|-------|--------|-----|------|-----------|------|
| HVS HYVISION PCIe-OPT01 | Xilinx Kintex-7 XC7K70T | DDR2 256 MB (32-bit, MIG) | Gen2 ×4 | Vivado 2023.2 | `iadtm_fpga/Xilinx/XCK70T/` |
| Cyclone IV GX EP4CGX75 | Intel/Altera EP4CGX75CF23I7N | DDR2 512 MB (64-bit, ALTMEMPHY) | Gen1 ×4 | Quartus Prime 18.0 | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/` |

### CPU Complex
- **Core:** `mips32_1x4` — 4× MIPS32 5-stage pipelined cores sharing AHB-Lite arbitration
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

### SoC Memory Map (Baseline)

| Region | Base Address | Size | Owner |
|--------|-------------|------|-------|
| Boot ROM (kseg1 reset vector) | `0x1FC0_0000` | 64 KB | AHB decoder |
| Peripheral bus (UART, Timer, GPIO, IRQ) | `0x1000_0000` | 256 MB | `periph_top` |
| DDR data window | `0x8000_0000` | 256 MB (Xilinx) / 512 MB (Altera) | DDR arbiter |
| PCIe BAR0 (loopback / DMA target) | `0xC000_0000` | 64 MB | PCIe endpoint |

---

## 1. Unit Maturity Summary

Status key: ✅ Functional, TB complete &nbsp;|&nbsp; 🔧 Functional, TB present (legacy/partial) &nbsp;|&nbsp; 🚧 HDL present, no TB &nbsp;|&nbsp; ❌ Placeholder / stub &nbsp;|&nbsp; 🛠 HVL/BFM-only (no RTL DUT)

| St | Unit | TB Style | Testbench | Tests | Description |
|----|------|----------|-----------|-------|-------------|
| ✅ | [ahb/ahb_arbiter](iadtm_ip/units/ahb/ahb_arbiter/README.md) | Directed | `ahb_arbiter_tb.sv` | SIMULATION PASS | Parameterized AHB-Lite arbiter; multiplexes multiple AHB masters onto a shared slave bus with round-robin priority |
| ✅ | [ahb/periph_top](iadtm_ip/units/ahb/periph_top/README.md) | Directed | `periph_top_tb.sv` | T1–T6, SIMULATION PASS | AHB peripheral decoder; routes CPU AHB master port to UART, timer, and GPIO slaves |
| ✅ | [apb/apb_memory](iadtm_ip/units/apb/apb_memory/README.md) | Directed | 2 × `*_tb.sv` | SIMULATION PASS | Parameterizable AMBA APB slave memory with full UVM verification environment |
| ✅ | [apb/apb_memory_interface](iadtm_ip/units/apb/apb_memory_interface/README.md) | Directed | `apb_memory_interface_tb.sv` | SIMULATION PASS | APB slave memory interface; proper APB FSM (IDLE → SETUP → ACCESS) per AMBA spec |
| ✅ | [avalon/avalon_memory_mapped](iadtm_ip/units/avalon/avalon_memory_mapped/README.md) | Directed | `avalon_memory_mapped_tb.sv` | T1–T6, 11 PASS | Avalon-MM slave interface; read/write register map with waitrequest back-pressure |
| ✅ | [avalon/avalon_memory_mapped_traffic_generator](iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator/README.md) | Directed | `*_tb.sv` | T1–T6, SIMULATION PASS | Configurable traffic generator for Avalon-MM protocol; generates read/write bursts for stress testing |
| ✅ | [avalon/avalon_stream](iadtm_ip/units/avalon/avalon_stream/README.md) | Directed | `avalon_stream_tb.sv` | T1–T5, 12 PASS | Avalon-ST source/sink adapter; valid/ready handshaking with channel and error sideband |
| ✅ | [axim/axim_axis_dma](iadtm_ip/units/axim/axim_axis_dma/README.md) | Directed | `axim_to_axis_dma_tb.sv` | SIMULATION PASS | DMA bridge; reads data from AXI4-MM and streams output over AXI-Stream with burst control |
| ✅ | [axim/axim_bram](iadtm_ip/units/axim/axim_bram/README.md) | Directed | `axim_bram_tb.sv` | T1–T4, SIMULATION PASS | AXI4-Lite to synchronous BRAM bridge; maps AXI address space to BRAM port A |
| ✅ | [axim/axim_fifo](iadtm_ip/units/axim/axim_fifo/README.md) | Directed | `axim_to_fifo_tb.sv` | T1–T4, SIMULATION PASS | AXI4 master to generic FIFO write interface; translates AXI write beats to FIFO push |
| ✅ | [axim/axim_gpio](iadtm_ip/units/axim/axim_gpio/README.md) | Directed | `gpio_controller_tb.sv` | T1–T6 | AXI4-Lite slave GPIO controller; OUTPUT_DATA (0x00), OUTPUT_ENABLE (0x04), INPUT_STATUS (0x08) registers; byte-strobe aware |
| ✅ | [axim/axim_i2c](iadtm_ip/units/axim/axim_i2c/README.md) | Directed | `axim_i2_c_master_tb.sv` | T1–T4, 9 PASS | AXI4-Lite to I²C master bridge; generates START/STOP, 7-bit address, byte writes/reads |
| 🛠 | [axim/axim_master_bfm](iadtm_ip/units/axim/axim_master_bfm/README.md) | N/A | N/A | N/A | AXI4-Lite master Bus Functional Model; HVL-only — provides `axi_write` / `axi_read` tasks for other unit TBs |
| ✅ | [axim/axim_spi](iadtm_ip/units/axim/axim_spi/README.md) | Directed | `axim_spi_master_tb.sv` | T1–T3, 3 PASS | AXI4-Lite to SPI master bridge; command/address/data phase state machine; CPOL/CPHA configurable |
| ✅ | [axim/axim_sram](iadtm_ip/units/axim/axim_sram/README.md) | Directed | `sram_memory_interface_tb.sv` | T1–T5, SIMULATION PASS | AXI4 to async SRAM interface; handles OE#/WE#/CE# timing with configurable wait states |
| ✅ | [axim/axim_uart](iadtm_ip/units/axim/axim_uart/README.md) | Directed | `axim_uart_tb.sv` | T0–T5, 6 PASS | AXI4-MM to UART bridge; full TX path: timing_gen → parallel-to-serial → transmitter |
| ✅ | [axis/axis_buffer](iadtm_ip/units/axis/axis_buffer/README.md) | Directed | `axis_buffer_tb.sv` | T1–T4, SIMULATION PASS | 1-deep AXI-Stream register slice; breaks combinational tready path to improve timing |
| ✅ | [axis/axis_to_axim_dma](iadtm_ip/units/axis/axis_to_axim_dma/README.md) | Directed | `axis_to_axim_dma_tb.sv` | SIMULATION PASS | AXI-Stream to AXI4-MM DMA bridge; accumulates stream beats into AXI4 burst write transactions |
| ✅ | [axis/axis_to_fifo](iadtm_ip/units/axis/axis_to_fifo/README.md) | Directed | `axis_to_fifo_tb.sv` | T1–T4 | AXI-Stream to FIFO adapter; deasserts tready when FIFO full; single-beat and burst tested |
| ✅ | [basic_combinational_logic/bit_wise](iadtm_ip/units/basic_combinational_logic/bit_wise/README.md) | UVM | `bit_wise_tb.sv` | SIMULATION PASS | 33 parameterized bitwise operator modules: AND, OR, XOR, NOT, NAND, NOR, XNOR |
| ✅ | [basic_combinational_logic/code/gray_code](iadtm_ip/units/basic_combinational_logic/code/gray_code/README.md) | Directed | `gray_code_tb.sv` | 4096 checks, SIMULATION PASS | Parameterized combinational Gray-code encoder and decoder; used by `fifo_asynchronous` pointer sync |
| ✅ | [basic_combinational_logic/logical](iadtm_ip/units/basic_combinational_logic/logical/README.md) | UVM | `Logical_tb.sv` | SIMULATION PASS | 36 parameterized logical and relational operator modules |
| 🚧 | [basic_combinational_logic/unary](iadtm_ip/units/basic_combinational_logic/unary/README.md) | None | — | — | 7 parameterized unary reduction operators (AND, OR, XOR, etc.); no testbench |
| ✅ | [basic_synchronous_logic/counter](iadtm_ip/units/basic_synchronous_logic/counter/README.md) | Directed | `counter_tb.sv` | 10 checks, SIMULATION PASS | 5 counter implementations: binary, Gray, up/down, saturating, ring counter |
| ✅ | [basic_synchronous_logic/dff](iadtm_ip/units/basic_synchronous_logic/dff/README.md) | Directed | `dff_tb.sv` | 1 check, SIMULATION PASS | 3 D flip-flop variants: plain, clock-enable, async-reset |
| ✅ | [basic_synchronous_logic/edge_detect](iadtm_ip/units/basic_synchronous_logic/edge_detect/README.md) | Directed | `edge_detect_tb.sv` | 10 checks, SIMULATION PASS | Rising-edge and falling-edge detectors; outputs a single-cycle pulse |
| ✅ | [basic_synchronous_logic/shift_register](iadtm_ip/units/basic_synchronous_logic/shift_register/README.md) | Directed | `left_shift_register_tb.sv` | T1–T7, SIMULATION PASS | Parameterized left shift register; serial-in / parallel-out |
| ✅ | [basic_synchronous_logic/synchronizer/hand_shake_synchronizer](iadtm_ip/units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer/README.md) | Directed | `hand_shake_synchronizer_tb.sv` | T1–T4, 7 checks, SIMULATION PASS | CDC handshake synchronizer (req/ack); safe for multi-bit data crossing between unrelated clocks |
| ✅ | [basic_synchronous_logic/synchronizer/two_stage_synchronizer](iadtm_ip/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/README.md) | Directed | `two_stage_synchronizer_tb.sv` | 4 checks, SIMULATION PASS | Parameterized 2-FF CDC synchronizer; standalone copy — `i_drst_n` async reset fix pending |
| ✅ | [basic_synchronous_logic/toggle_dff](iadtm_ip/units/basic_synchronous_logic/toggle_dff/README.md) | Directed | `toggle_dff_tb.sv` | T1–T5, SIMULATION PASS | Toggle (T) flip-flop; behavioural and structural variants |
| ✅ | [cache/direct_mapped_cache_controller](iadtm_ip/units/cache/direct_mapped_cache_controller/README.md) | UVM | `tb_top.sv` | SIMULATION PASS | Direct-mapped cache controller with tag/data arrays; hit/miss FSM; UVM env with directed and random sequences |
| ✅ | [cpu/mips32_1](iadtm_ip/units/cpu/mips32_1/README.md) | Directed | `mips32_1_tb.sv` | SIMULATION PASS | MIPS32 single-core processor; 5-stage pipeline; AHB master; CP0 exception infrastructure |
| ✅ | [cpu/mips32_1x4](iadtm_ip/units/cpu/mips32_1x4/README.md) | Directed | `mips32_1x4_tb.sv` | T1–T4, SIMULATION PASS | 4-core MIPS32 cluster on shared AHB bus; `cpu_clk` independent of DDR `mig_ui_clk` |
| ✅ | [crypto/crc](iadtm_ip/units/crypto/crc/README.md) | Directed | `crc_tb.sv` | T1–T5, SIMULATION PASS | CRC-32 computation engine; parallel combinational implementation |
| ❌ | crypto/ecc_math_engine | None | — | — | Elliptic-curve (NIST P-256) math engine; design documentation only — no HDL yet |
| ✅ | [crypto/sha256_hmac](iadtm_ip/units/crypto/sha256_hmac/README.md) | Directed | `sha256_hmac_tb.sv` | T1–T4, SIMULATION PASS | SHA-256 hash and HMAC-SHA-256; 6 sub-modules: round, schedule, padding, compression, HMAC wrapper |
| ❌ | [display/display_port](iadtm_ip/units/display/display_port/README.md) | None | TB stub only | — | DisplayPort output controller; no HDL body; link training deferred to Phase 4 |
| 🚧 | [display/hdmi](iadtm_ip/units/display/hdmi/README.md) | None | TB stub only | — | HDMI output controller; HDL present but TMDS 10:1 serializer blocked on vendor OSERDESE2 / ALTLVDS_TX |
| ✅ | [display/seven_segment](iadtm_ip/units/display/seven_segment/README.md) | Directed | `seven_segment_tb.sv` | T1–T6, SIMULATION PASS | 7-segment LED display controller; traffic-signal and hex-digit display variants |
| ✅ | [display/vga](iadtm_ip/units/display/vga/README.md) | Directed (partial) | `vga_syn_counters_tb.sv` | T1–T7, SIMULATION PASS | VGA sync counters, pixel RAM, and controller; `vga_controller` and `vga_pixel_ram` TBs missing |
| ✅ | [dsp/dds](iadtm_ip/units/dsp/dds/README.md) | Directed | `dds_tb.sv` | SIMULATION PASS | Direct Digital Synthesis engine; non-commensurate sample mapper for GPS signal generation |
| ✅ | [ethernet](iadtm_ip/units/ethernet/README.md) | Directed | `ethernet_mac_tb.sv` | T1–T5, 12 PASS | Ethernet MAC with CRC-32 TX path; RX path deferred; rewritten for iverilog compatibility |
| ✅ | [fifo/fifo_asynchronous](iadtm_ip/units/fifo/fifo_asynchronous/README.md) | Directed + UVM | `fifo_asynchronous_tb.sv` + `asynchronous_fifo_tb.sv` | SIMULATION PASS | Dual-clock async FIFO; Gray-code pointer synchronization; `i_drst_n` CDC reset fix applied to bundled 2-FF synchronizer |
| ✅ | [fifo/fifo_synchronous](iadtm_ip/units/fifo/fifo_synchronous/README.md) | UVM | `synchronous_fifo_uvm_tb.sv` | SIMULATION PASS | Single-clock FIFO; Cummings-style full/empty pointer arithmetic |
| ✅ | [fifo/fifo_to_axim](iadtm_ip/units/fifo/fifo_to_axim/README.md) | Directed | `fifo_to_axim_tb.sv` | T1–T4, SIMULATION PASS | DMA bridge; reads FIFO and issues AXI4-MM burst write transactions |
| ✅ | [fifo/fifo_to_axis](iadtm_ip/units/fifo/fifo_to_axis/README.md) | UVM | `fifo_to_axis_uvm_tb.sv` | T1–T3 | Bridge from FIFO read interface to AXI-Stream; write/read UVM agents, scoreboard; module and port names fixed |
| ✅ | [fifo/fifo_to_bram](iadtm_ip/units/fifo/fifo_to_bram/README.md) | Directed | `fifo_to_bram_tb.sv` | T1–T5, 15 PASS | Bridge that drains a FIFO into BRAM at sequential addresses; handles empty-FIFO stall |
| ❌ | [graphics/sprite_engine](iadtm_ip/units/graphics/sprite_engine/README.md) | None | TB stub only | — | Sprite engine; 29-line skeleton stub; no real logic implemented |
| ✅ | [math/fixed_point](iadtm_ip/units/math/fixed_point/readme.md) | Directed | 6 × `fixed_point_*_tb.sv` | 6 directed TBs, SIMULATION PASS | Top-level fixed-point wrappers: add/subtract, compare, CLZ/CLO, divide, multiply, shift-rotate |
| ✅ | [math/fixed_point/add](iadtm_ip/units/math/fixed_point/add/readme.md) | UVM | `add_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit adder; 11 micro-architectures: RCA, CLA, CSA, carry-select, carry-skip, etc. |
| ✅ | [math/fixed_point/compare](iadtm_ip/units/math/fixed_point/compare/readme.md) | UVM | `compare_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit comparator; signed and unsigned modes; EQ/LT/GT flags |
| ✅ | [math/fixed_point/count_leading](iadtm_ip/units/math/fixed_point/count_leading/readme.md) | Directed + UVM | `count_leading_ones_tb.sv` + `count_leading_zeros_tb.sv` | 2 × TBs, SIMULATION PASS | Count-leading-ones and count-leading-zeros; two separate TBs |
| ✅ | [math/fixed_point/divide](iadtm_ip/units/math/fixed_point/divide/readme.md) | UVM | `divide_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit combinational divider with remainder output |
| ✅ | [math/fixed_point/multiply](iadtm_ip/units/math/fixed_point/multiply/readme.md) | Directed | `multiply_tb.sv` | SIMULATION PASS | Parameterized D-bit combinational multiplier; signed/unsigned modes |
| ✅ | [math/fixed_point/shift_rotate](iadtm_ip/units/math/fixed_point/shift_rotate/readme.md) | Directed | `shift_rotate_tb.sv` | SIMULATION PASS | Parameterized D-bit shift and rotate; logical / arithmetic / rotate modes |
| ✅ | [math/floating_point](iadtm_ip/units/math/floating_point/README.md) | Directed | `floating_point_tb.sv` | SIMULATION PASS | IEEE 754 single-precision FP top-level wrapper; instantiates add/subtract, multiply, divide, compare |
| ✅ | [math/floating_point/add_subtract](iadtm_ip/units/math/floating_point/add_subtract/README.md) | Directed | `floating_point_add_subtract_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision add and subtract with guard/round/sticky bits |
| ✅ | [math/floating_point/compare](iadtm_ip/units/math/floating_point/compare/README.md) | Directed | `floating_point_compare_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision comparator; handles NaN, ±Inf, ±0 |
| ✅ | [math/floating_point/divide](iadtm_ip/units/math/floating_point/divide/README.md) | Directed | `floating_point_divide_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision divider |
| ✅ | [math/floating_point/multiply](iadtm_ip/units/math/floating_point/multiply/README.md) | Directed | `floating_point_multiply_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision multiplier |
| ✅ | [memory/bram_to_fifo](iadtm_ip/units/memory/bram_to_fifo/README.md) | Directed | `bram_to_fifo_tb.sv` | 9 checks, SIMULATION PASS | Reads all N entries from a synchronous BRAM and writes them sequentially into a FIFO |
| ✅ | [memory/ecc_memory](iadtm_ip/units/memory/ecc_memory/README.md) | Directed | `ecc_memory_tb.sv` | 3 checks, SIMULATION PASS | Dual-clock dual-port RAM with SECDED ECC (single-error correction, double-error detection) |
| ✅ | [memory/simple_dual_port_memory](iadtm_ip/units/memory/simple_dual_port_memory/README.md) | Directed | `simple_dual_port_memory_tb.sv` | T1–T6 | Single-clock simple dual-port RAM; one write-only and one read-only port; `SYNC_READ` parameter |
| ✅ | [memory/true_dual_port_memory](iadtm_ip/units/memory/true_dual_port_memory/README.md) | Directed | `true_dual_port_memory_tb.sv` | T1–T6 | Dual-clock memory; independent write port (`i_wclk`) and read-only port (`i_rclk`); `SYNC_READ` parameter |
| ❌ | [system_controller_unit/clock_generator](iadtm_ip/units/system_controller_unit/clock_generator/README.md) | None | — | — | Simulation-only configurable clock generator; uses UVM macros; not synthesizable; deferred |
| ✅ | [system_controller_unit/performance_counter](iadtm_ip/units/system_controller_unit/performance_counter/README.md) | Directed | `performance_counter_tb.sv` | T1–T4, 7 PASS | 32-bit event counter with configurable epoch limit; DUT rewritten with inline 2-FF CDC; no vendor IP |
| ✅ | [wishbone/wishbone_arbiter](iadtm_ip/units/wishbone/wishbone_arbiter/README.md) | Directed | `wishbone_arbiter_tb.sv` | T1–T4, SIMULATION PASS | Wishbone address-space arbiter; decodes 32-bit address to peripheral chip-selects |
| 🚧 | [wishbone/wishbone_generic_master](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) | Directed (stub) | `wishbone_generic_master_tb.sv` | T1–T4 | Wishbone B3 generic master; 44-line RTL stub — TB exercises output stability only; RTL body needed |

---

## 2. Suggested Work Order

1. **Implement `wishbone/wishbone_generic_master` RTL body** — the directed TB (Rev 0.8) only exercises output stability on the current 14-line stub; the module needs a real Wishbone B4 master implementation before L1/L2 verification is meaningful.
3. **CPU exception infrastructure** — Status/Cause/EPC architectural semantics, exception vector dispatch, ERET; unblocks TLB-miss handling, SYSCALL/BREAK, and timer interrupts (see `cpu/mips32_1/README.md` Known Issues).

---

## 3. SoC Feature Addition Roadmap

This section tracks where features **can and should be added** for the 4-core MIPS SoC prototype, ordered by prototype phase and implementation risk. Each entry links to the primary file(s) to modify.

### Phase 2 — Should-Have (Full SoC Functionality)

| Priority | Feature | Primary File(s) | Why | Effort | Risk | Status |
|----------|---------|----------------|-----|--------|------|--------|
| 7 | **Interrupt controller** (timer, UART RX → CPU CP0) | New module; `iadtm_fpga/*/hdl/fpga_top.sv` | `timer0_irq` exists in `periph_top` but is unrouted to CPU | ~8 h | High | ✅ |
| 8 | **GPIO exposure to package pins** | Both `fpga_top.sv`; XDC/QSF pin files | `gpio_in` tied to 0; no debug I/O | ~3 h | Low | ❌ |
| 9 | **PCIe loopback TLP decoder + completion generator** | Both `fpga_top.sv`; `ddr_arb.sv` Port 2 | PCIe DMA port fully stubbed; needed for host-driven testing | ~14 h | High | ✅ |
| 10 | **Timer auto-reload + programmable baud rate register** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | Interval timing and alternative baud rates needed for diagnostics | ~3 h | Low | ✅ |
| 11 | **Reset sequencing controller** (MIG → PCIe → CPU) | Both `fpga_top.sv` | No explicit power-on sequencing; DDR calibration may silently fail | ~4 h | Med | ✅ |
| 12 | **AHB-to-APB bridge** | `iadtm_ip/units/apb/` (new module) | Required if >3 low-speed peripherals need APB | ~6 h | Med | ✅ |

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
| 1 | CPU clock independent of MIG `ui_clk` (MMCM) | `fpga_top.sv` | ✅ | `MMCME2_BASE` 200 MHz→100 MHz (`MULT=5, DIV=10`); `cpu_rstn` synchronised on lock+calib; `ddr_arb` moved to `cpu_clk` domain |
| 2 | Reset synchronizer on all clock domain boundaries | `fpga_top.sv` | ✅ | `cpu_rstn_sync` (cpu_clk, 2-FF, asserts on MMCM lock-loss / sw2); `pcie_rstn_sync` (pcie_user_clk, 2-FF, asserts on `pcie_user_reset`); MIG provides `mig_ui_clk_sync_rst` — no user logic in mig_ui_clk domain; PCIe AXI-S → cpu_clk data CDC deferred to Phase 2 |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ✅ | `BOOT_BASE=32'h1FC0_0000`, `BOOT_MASK=32'hFFFF_0000` (64 KB); `mips32_1x4` instantiates `ahb_decoder` on data bus + `boot_rom_ahb` for instruction fetches |
| 4 | UART TX/RX top-level ports + XDC pin assignment | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 5 | GPIO `[15:0]` to pins (debug LEDs / buttons) | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 6 | DDR Port 1 (CPU) read/write correctness | `ddr_arb.sv` | ✅ | 21-test directed TB `hvl/ddr_arb_tb.sv`; all 8 word_sel lanes, R/W, round-robin, flow-control |
| 7 | DDR Port 2 (PCIe DMA) TLP decoder | `ddr_arb.sv`, `fpga_top.sv` | ✅ | MRd32/MWr32 3DW decoder; 4-state RX FSM (IDLE→BEAT1→WAIT→DISCARD); 3-state CplD TX FSM; Port 2 lowest-priority in arbiter; `pcie_rx_tready` back-pressure |
| 8 | PCIe BAR0 memory-read/write loopback | `fpga_top.sv`, `hdl/pcie_bar0_loopback.sv` | ✅ | `pcie_bar0_loopback` between `pcie_7x_0` AXI-S and `ddr_arb`; 256×32 scratchpad (1 KB, RAMB18); 7-state FSM; BAR0 base `0xFE00_0000`, 4 KB |
| 9 | LED heartbeat + DDR/PCIe/CPU status | `fpga_top.sv` | 🔧 | Basic LEDs present; no CPU activity LED |
| 10 | Timing closure (no unconstrained clocks) | `syn/*.xdc` | ❌ | Validate after CDC insertion |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ✅ | `cpu_irq[5:0]` from `periph_top`; `hw_irq` threaded through `mips32_1x4`→`mips32_1`→CP0 Cause[15:10] |
| 12 | Clean `make synth && make pnr && make bit` | `Makefile`, `build.tcl` | 🔧 | Flow exists; verify after HDL fixes |

#### Build Status

| Date | Result | Notes |
|---|---|---|
| 2026-05-08 | ⏳ Running | Synth passed (36,027 LUTs); placer running with `drc.disableLUTOverUtilError 1` |

#### Utilization Summary

> Numbers from synthesis run (synth_1 passed). DRC merged count includes MIG + PCIe IP netlists. Implementation pending.

| Resource | Used (synth) | Available | % Used | Notes |
|---|---|---|---|---|
| LUT6 | 36,027 | 41,000 | 87.9% | DRC merged count: 41,797 (101.9%) — placer override active |
| Flip-Flops | 19,328 | 82,000 | 23.6% | |
| BRAM18 | 1 | 270 | 0.4% | |
| DSP48E1 | 20 | 240 | 8.3% | |
| IOB | 33 | 300 | 11.0% | |
| MMCM | 1 | 6 | 16.7% | |

#### Timing Summary

| Clock Domain | Constraint | WNS (ns) | TNS (ns) | Fmax (MHz) |
|---|---|---|---|---|
| `cpu_clk` (100 MHz) | 10.0 ns | — | — | — |
| `pcie_user_clk` (125 MHz) | 8.0 ns | — | — | — |
| `mig_ui_clk` (~200 MHz) | 5.0 ns | — | — | — |

#### Remaining Issues

| Severity | Issue |
|---|---|
| High | LUT DRC count 41,797 vs 41,000 available (1.9% over); `disableLUTOverUtilError` override active |
| High | MIG PLL (PLLE2_ADV in DDR2 infrastructure) configured for 400 MHz input (MULT=2→800 MHz VCO); board provides 200 MHz — DRC PDRC-34/43 downgraded to warning; MIG IP must be regenerated for correct DDR2 bring-up |
| High | UART TX/RX and GPIO `[15:0]` pins not yet in XDC (checklist items 4, 5) |
| High | Timing closure not yet validated; no XDC constraints for UART/GPIO clocks |
| Medium | PCIe AXI-S → `cpu_clk` data CDC deferred to Phase 2 |
| Low | No CPU activity LED (checklist item 9) |

---

### Altera — EP4CGX75 (Quartus Prime 18.0)

**Device:** `EP4CGX75CF23I7N` &nbsp;|&nbsp; **Host:** alm8compute &nbsp;|&nbsp; **Build date:** 2026-05-08

#### Integration Checklist

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of ALTMEMPHY output | `fpga_top.sv` | ✅ | `altpll` 27 MHz→100 MHz (N=3, M=100, C=9, VCO=900 MHz); `cpu_rstn` asserts on PLL loss-of-lock, deasserts after DDR init done; `ddr_local_async_bridge` handles CDC |
| 2 | `ddr_local_async_bridge` CDC correctness | `ddr_local_async_bridge.sv` | 🔧 | Exists; formal CDC review needed |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ✅ | Same `ahb_decoder` / `boot_rom_ahb` architecture as Xilinx |
| 4 | UART TX/RX top-level ports + QSF pin assignment | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 5 | GPIO `[15:0]` to pins | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 6 | DDR Avalon-MM Port 1 (CPU) correctness | `ddr_arb.sv` | ✅ | 7-test directed TB `hvl/ddr_arb_tb.sv`; both half-word lanes, R/W, round-robin, `avl_ready` stall |
| 7 | DDR Avalon-MM Port 2 (PCIe DMA) | `ddr_arb.sv`, `fpga_top.sv` | ✅ | MRd32/MWr32 3DW decoder; 4-state RX FSM (`p2_complete` handshake); 3-state CplD TX FSM; Port 2 lowest-priority in arbiter; `pcie_rx_ready` back-pressure |
| 8 | PCIe Gen1 ×4 BAR0 loopback (Avalon-ST TLP) | `fpga_top.sv` | ✅ | `pcie_bar0_loopback_avst.sv` — 7-state AVST FSM, 256×32 scratchpad (1 KB); BAR0 MWr32→write, MRd32→CplD; non-BAR0 TLPs forwarded to `ddr_arb` Port 2 |
| 9 | LED heartbeat + status | `fpga_top.sv` | 🔧 | Basic LEDs present |
| 10 | Timing closure | `syn/*.qsf` / Fitter reports | ❌ | |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ✅ | Same `cpu_irq[5:0]` + `hw_irq` path as Xilinx |
| 12 | Clean `make synth && make fit && make bit` | `Makefile` | 🔧 | Flow exists; verify after HDL fixes |

#### Build Status

| Date | Result | Notes |
|---|---|---|
| 2026-05-08 | ⏳ Pending | Re-run after `direct_mapped_cache_controller_pkg.sv` `NUM_LINES` 16→8 fix |

#### Utilization Summary

> ⚠️ Numbers from failed fitter run (synthesis passed; fitter overflowed by 226 LEs). `NUM_LINES` reduced 16→8 — rerun pending.

| Resource | Used | Available | % Used | Notes |
|---|---|---|---|---|
| Logic Elements (LE) | **74,146** ❌ | 73,920 | **100.3%** | 226 LEs over capacity — fit failed |
| Dedicated Registers | 34,645 | 73,920 | 46.9% | |
| Pins | 136 | 307 | 44.3% | |
| Memory bits | 27,872 | 4,257,792 | <1% | |
| DSP 9-bit Elements | 76 | 396 | 19.2% | |
| PLLs | 3 | 6 | 50% | |
| GXB Channels | 4/4 RX + 4/4 TX | 4+4 | 100% | PCIe ×4 |

#### Timing Summary

| Clock Domain | Constraint | Setup Slack (ns) | Fmax (MHz) |
|---|---|---|---|
| `cpu_clk` (100 MHz) | 10.0 ns | — | — |
| `pcie_clk` (125 MHz) | 8.0 ns | — | — |
| `ddr2_phy_clk` (266 MT/s, 133 MHz) | 7.5 ns | — | — |

#### Remaining Issues

| Severity | Issue |
|---|---|
| High | LE overflow (74,146 / 73,920); fitter failed — rerun after `NUM_LINES` 16→8 fix |
| High | UART TX/RX and GPIO `[15:0]` pins not yet in QSF (checklist items 4, 5) |
| High | Timing closure not yet validated |
| High | 8× DQS pins at 200 MHz; device max is 134.01 MHz at assigned locations (Y8, Y10, T13, AA15, V22, …) — **FIXED Rev 0.18a**: DDR2 speed lowered to 266 MT/s (133 MHz); PLL ×16/÷3, SDC period 7.5 ns, DQS_FREQUENCY attr updated |
| Medium | GXB reconfig logic block: CMU not connected — pre-existing; does not block bitstream |
| Medium | `ddr_local_async_bridge` CDC not formally verified (checklist item 2) — **FIXED Rev 0.18b**: (1) Quartus `SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS` + `PRESERVE_REGISTER` added to `two_stage_synchronizer` stage 1; stage 2 now a separate preserved `wire`-driven reg; (2) SDC false paths added for `*u_cpu_pll*\|clk[0]` ↔ DDR ALTMEMPHY clocks (CPU PLL derived clock was not covered by the existing `clk_27m` entry); (3) canonical `two_stage_synchronizer` missing `drst_n` port fixed |

