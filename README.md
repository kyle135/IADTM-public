# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of commits (Rev 0.16: five Section-3 items closed — `performance_counter`
DUT fully rewritten (iverilog-compatible CDC), `fifo_to_bram` and `axim_i2c` DUTs
fixed and directed TBs added; `avalon/avalon_memory_mapped`, `avalon/avalon_stream`,
and `ethernet/ethernet_mac` Makefiles + filelists added; all TBs passing under iverilog).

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

## 1. Empty / Skeleton Files — Need Implementation

| Priority | Unit | File | Notes |
|----------|------|------|-------|
| P2 | `graphics/sprite_engine` | `sprite_engine.sv` | 29-line skeleton stub committed in `28da457`; needs body + connection to graphics pipeline |

---

## 2. Testbenches Missing — HDL Appears Functional

| Priority | Unit | Notes |
|----------|------|-------|
| P3 | `display/hdmi` | HDL present (137 lines); TMDS serializer needs vendor OSERDESE2 / ALTLVDS_TX before TB |
| P3 | `display/display_port` | HDL present (245 lines); link training stub; defer until after Phase 3 |

---

## 3. Unit Maturity Summary

| Tier | Unit | State |
|------|------|-------|
| ✅ B — Functional, TB upgraded | `axim/axim_uart` | RTL bugs fixed (timing_gen, transmitter, P2S); `axim_uart_tb.sv` rewritten — self-checking TX path, 6 directed tests (T00 idle-high + T01–T05 byte framing) |
| 🔧 B — Functional, debt | `axim/axim_sram` | HDL fixed; directed TB added Rev 0.8 (`sram_memory_interface_tb.sv`) |
| ✅ B — Functional, TB upgraded | `axim/axim_spi` | RTL complete; `axim_spi_master_tb.sv` upgraded — MOSI capture + deterministic MISO injection, 3 tests (WRITE, READ, back-to-back) |
| 🔧 B — Functional, debt | `axim/axim_bram` | HDL present; pre-existing `axim_bram_tb.sv` (292 lines) |
| 🔧 B — Functional, debt | `axim/axim_fifo` | HDL present; pre-existing `axim_to_fifo_tb.sv` (319 lines) |
| ✅ B — Functional, TB upgraded | `axim/axim_i2c` | DUT fully rewritten (iverilog-compatible AXI4-Lite→I2C master, proper START/STOP); `axim_i2_c_master_tb.sv` rewritten — 9 directed tests (reset, AXI read stub, AXI write→I2C transaction, addr/data capture, IDLE return) |
| 🔧 B — Functional, debt | `axim/axim_gpio` | HDL present (162 lines); directed TB added Rev 0.8 (`gpio_controller_tb.sv`) |
| 🔧 B — Functional, debt | `axis/axis_buffer` | HDL present; pre-existing `axis_buffer_tb.sv` (131 lines) |
| 🔧 B — Functional, debt | `axis/axis_to_fifo` | HDL present; pre-existing `axis_to_fifo_tb.sv` (284 lines) |
| 🔧 B — Functional, debt | `fifo/fifo_to_axis` | HDL present, TB registered |
| ✅ B — Functional, TB upgraded | `fifo/fifo_to_bram` | HDL present; UVM HVL replaced with directed `fifo_to_bram_tb.sv` — 15 PASS (reset, unarmed, 4-byte DMA transfer, disarm-reset, FIFO-empty stall) |
| 🔧 B — Functional, debt | `fifo/fifo_to_axim` | HDL present, TB registered |
| 🔧 B — Functional, debt | `memory/simple_dual_port_memory` | HDL present; pre-existing `simple_dual_port_memory_tb.sv` (367 lines) |
| 🔧 B — Functional, debt | `memory/true_dual_port_memory` | HDL present; pre-existing `true_dual_port_memory_tb.sv` (520 lines) |
| 🔧 B — Functional, debt | `display/seven_segment` | HDL present; pre-existing `seven_segment_tb.sv` (169 lines) |
| 🔧 B — Functional, debt | `display/vga` | All 3 RTL files have bodies; `vga_syn_counters` directed TB added in Rev 0.6; `vga_controller` and `vga_pixel_ram` TBs still missing |
| 🔧 B — Functional, debt | `display/hdmi` | HDL 137 lines; TMDS serializer needs vendor SerDes; no TB |
| 🔧 B — Functional, debt | `display/display_port` | HDL 245 lines; link training stub; no TB |
| ✅ B — Functional, TB upgraded | `avalon/avalon_memory_mapped` | HDL 106 lines; directed TB `avalon_memory_mapped_tb.sv` — 11 PASS; Makefile + filelist added |
| ✅ B — Functional, TB upgraded | `avalon/avalon_stream` | HDL 116 lines; directed TB `avalon_stream_tb.sv` — 12 PASS; Makefile + filelist added |
| ✅ B — Functional, TB upgraded | `ethernet/ethernet_mac` | DUT fully rewritten (iverilog-compatible CRC32, localparam states); `ethernet_mac_tb.sv` — 12 PASS; Makefile + filelist added |
| 🔧 B — Functional, debt | `basic_synchronous_logic/toggle_dff` | HDL complete; pre-existing `toggle_dff_tb.sv` (124 lines) |
| 🔧 B — Functional, debt | `basic_synchronous_logic/shift_register` | HDL stray-`;` fixed Rev 0.6; pre-existing `left_shift_register_tb.sv` (168 lines) |
| ✅ B — Functional, TB upgraded | `system_controller_unit` | See `performance_counter` below |
| 🔧 B — Functional, debt | `system_controller_unit/clock_generator` | Simulation-only (UVM macros, not synthesizable); deferred |
| ✅ B — Functional, TB upgraded | `system_controller_unit/performance_counter` | DUT rewritten — vendor IP replaced with inline 2-FF CDC, `rtl_common.vh` dependency removed; `performance_counter_tb.sv` iverilog-compatible — 7 PASS (`EPOCH_LIMIT=100`); Makefile + filelist added |
| ❌ D — Placeholder | `wishbone/wishbone_generic_master` | 14-line stub; directed TB added Rev 0.8 (`wishbone_generic_master_tb.sv`, output-stability only; RTL body still empty) |
| ❌ D — Placeholder | `graphics/sprite_engine` | 29-line skeleton stub; TB present but exercises no logic |
| ❌ D — Placeholder | `fifo/fifo_read_buffer` | Directory and placeholder files removed (Rev 0.3); decision pending |

---

## 4. Suggested Work Order

1. **Implement `wishbone/wishbone_generic_master` RTL body** — the directed TB (Rev 0.8) only exercises output stability on the current 14-line stub; the module needs a real Wishbone B4 master implementation before L1/L2 verification is meaningful.
3. **CPU exception infrastructure** — Status/Cause/EPC architectural semantics, exception vector dispatch, ERET; unblocks TLB-miss handling, SYSCALL/BREAK, and timer interrupts (see `cpu/mips32_1/README.md` Known Issues).

---

## 5. SoC Feature Addition Roadmap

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

## 6. Board Integration Checklist

Status key: ✅ Complete &nbsp;|&nbsp; 🔧 Partial &nbsp;|&nbsp; ❌ Not started

### Xilinx — XC7K70T (Vivado 2023.2)

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of MIG `ui_clk` (MMCM) | `fpga_top.sv` | ✅ | `MMCME2_BASE` 200 MHz→100 MHz (`MULT=5, DIV=10`); `cpu_rstn` synchronised on lock+calib; `ddr_arb` moved to `cpu_clk` domain |
| 2 | Reset synchronizer on all clock domain boundaries | `fpga_top.sv` | ✅ | `cpu_rstn_sync` (cpu_clk, 2-FF, asserts on MMCM lock-loss / sw2); `pcie_rstn_sync` (pcie_user_clk, 2-FF, asserts on `pcie_user_reset`); MIG provides `mig_ui_clk_sync_rst` — no user logic in mig_ui_clk domain; PCIe AXI-S → cpu_clk data CDC deferred to Phase 2 |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ✅ | `BOOT_BASE=32'h1FC0_0000`, `BOOT_MASK=32'hFFFF_0000` (64 KB); `mips32_1x4` instantiates `ahb_decoder` on data bus + `boot_rom_ahb` for instruction fetches; stale address comments fixed |
| 4 | UART TX/RX top-level ports + XDC pin assignment | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 5 | GPIO `[15:0]` to pins (debug LEDs / buttons) | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 6 | DDR Port 1 (CPU) read/write correctness | `ddr_arb.sv` | ✅ | 21-test directed TB `hvl/ddr_arb_tb.sv`; all 8 word_sel lanes, R/W, round-robin, flow-control |
| 7 | DDR Port 2 (PCIe DMA) TLP decoder | `ddr_arb.sv`, `fpga_top.sv` | ✅ | MRd32/MWr32 3DW decoder; 4-state RX FSM (IDLE→BEAT1→WAIT→DISCARD); 3-state CplD TX FSM; Port 2 lowest-priority in arbiter; `pcie_rx_tready` back-pressure |
| 8 | PCIe BAR0 memory-read/write loopback | `fpga_top.sv`, `hdl/pcie_bar0_loopback.sv` | ✅ | New `pcie_bar0_loopback` module inserted between `pcie_7x_0` AXI-S and `ddr_arb`; 256×32 on-chip scratchpad (1 KB, RAMB18); 7-state FSM: BAR0 MWr32→write scratchpad (posted), BAR0 MRd32→read+CplD (3-cycle), non-BAR0→replay to `ddr_arb`; loopback CplD priority over `ddr_arb` TX; BAR0 base `0xFE00_0000`, 4 KB (must match `pcie_7x_0` IP wizard) |
| 9 | LED heartbeat + DDR/PCIe/CPU status | `fpga_top.sv` | 🔧 | Basic LEDs present; no CPU activity LED |
| 10 | Timing closure (no unconstrained clocks) | `syn/*.xdc` | ❌ | Validate after CDC insertion |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ✅ | `cpu_irq[5:0]` from `periph_top`; `hw_irq` threaded through `mips32_1x4`→`mips32_1`→CP0 Cause[15:10] |
| 12 | Clean `make synth && make pnr && make bit` | `Makefile`, `build.tcl` | 🔧 | Flow exists; verify after HDL fixes |

### Altera — EP4CGX75 (Quartus Prime 18.0)

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of ALTMEMPHY output | `fpga_top.sv` | ✅ | `altpll` 27 MHz→100 MHz (N=3, M=100, C=9, VCO=900 MHz); `cpu_rstn` asserts on PLL loss-of-lock, deasserts after DDR init done; `ddr_local_async_bridge` handles CDC |
| 2 | `ddr_local_async_bridge` CDC correctness | `ddr_local_async_bridge.sv` | 🔧 | Exists; formal CDC review needed |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ✅ | Same `ahb_decoder` / `boot_rom_ahb` architecture as Xilinx; stale address comments fixed |
| 4 | UART TX/RX top-level ports + QSF pin assignment | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 5 | GPIO `[15:0]` to pins | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 6 | DDR Avalon-MM Port 1 (CPU) correctness | `ddr_arb.sv` | ✅ | 7-test directed TB `hvl/ddr_arb_tb.sv`; both half-word lanes, R/W, round-robin, `avl_ready` stall |
| 7 | DDR Avalon-MM Port 2 (PCIe DMA) | `ddr_arb.sv`, `fpga_top.sv` | ✅ | MRd32/MWr32 3DW decoder; 4-state RX FSM (separate always block, `p2_complete` handshake); 3-state CplD TX FSM; Port 2 lowest-priority in arbiter; `pcie_rx_ready` back-pressure |
| 8 | PCIe Gen1 ×4 BAR0 loopback (Avalon-ST TLP) | `fpga_top.sv` | ✅ | `pcie_bar0_loopback_avst.sv` — 7-state AVST FSM, 256×32 scratchpad (1 KB); BAR0 MWr32→write, MRd32→CplD; non-BAR0 TLPs forwarded to `ddr_arb` Port 2 |
| 9 | LED heartbeat + status | `fpga_top.sv` | 🔧 | Basic LEDs present |
| 10 | Timing closure | `syn/*.qsf` / Fitter reports | ❌ | |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ✅ | Same `cpu_irq[5:0]` + `hw_irq` path as Xilinx |
| 12 | Clean `make synth && make fit && make bit` | `Makefile` | 🔧 | Flow exists; verify after HDL fixes |
