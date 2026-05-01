# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of audit commits (build-system fixes, testbench additions, and unit READMEs).

Legend: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Buggy

---

## Revision History

| Rev | Date | Author | Summary | Scope |
|-----|------|--------|---------|-------|
| 0.1 | 2026-05-01 | — | Initial master work-tracking baseline; P0 compile errors catalogued | All units |
| 0.2 | 2026-05-01 | — | Added 4-core MIPS SoC prototype roadmap; board integration checklists for Xilinx XCK70T and Altera EP4CGX75; feature-addition priority matrix | `README.md`, SoC plan |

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
| **Phase 0** | Baseline audit — fix P0 compile blockers, lock memory map and clock/reset contract | 🔧 In Progress |
| **Phase 1** | Stabilize shared IP for CPU/AHB/UART/DDR/FPU paths; repair regression script | ❌ |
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

## 1. Completed in Most Recent Commit Batch

| # | Work Item |
|---|-----------|
| 1 | Build system: all snake_case filelist path fixes (`gray_code`, `hand_shake_synchronizer`, `two_stage_synchronizer`, `memory`, `simple_dual_port_memory`, `true_dual_port_memory`) |
| 2 | Build system: VIP `include` → `-include` (optional) for `axis_to_fifo`, `cache`, `fifo_to_axim`, `fifo_to_axis`, `fifo_to_bram`, `memory` Makefiles |
| 3 | Build system: HVL directory variables and `ALL_VERILOG_HVL_FILES` added to `fifo_to_axim`, `fifo_to_axis`, `fifo_to_bram`, `simple_dual_port_memory`, `true_dual_port_memory`, `hand_shake_synchronizer`, `two_stage_synchronizer` filelists |
| 4 | `axis/axis_to_axim_dma`: testbench complete — AXI4 slave model (AW/W/B), 4-burst directed test, back-pressure via `wready` |
| 5 | `graphics/sprite_engine` (was `SpriteEngine`): renamed to snake_case; testbench in `hvl/sprite_engine_tb.sv` — Wishbone B3 BFM tasks, combinational stub DUT, full test sequence with poll loop |
| 6 | `basic_synchronous_logic/counter` (was `Counter`): new `counter_tb.sv` covering `counter` and `binary_behavioral_counter` |
| 7 | `basic_synchronous_logic/synchronizer/two_stage_synchronizer` (was `Synchronizer`): new `two_stage_synchronizer_tb.sv` |
| 8 | `basic_synchronous_logic/edge_detect`: new `edge_detect_tb.sv` for both behavioural modules |
| 9 | `display/vga`: `bit_map_sequence_item.svh` fully rewritten — correct UVM class, 11 constraints, `do_copy`/`do_compare`/`convert2string` |
| 10 | README.md added for ~40 units (all audited units now documented) |

---

## 2. Compile Errors — Must Fix Before Any `make` Run Succeeds

All P0 items verified clean against source on 2026-05-01. The bugs listed below were
present at initial baseline but have since been resolved in the codebase.

| Priority | Unit | File | Bug | Status |
|----------|------|------|-----|--------|
| P0 | `axim/axim_uart` | `axim_uart_registers.sv` | Missing `module` keyword; missing commas between parameters | ✅ Fixed |
| P0 | `axim/axim_sram` | `sram_memory_interface.sv` | VHDL preamble in `.sv` file | ✅ Fixed |
| P0 | `basic_synchronous_logic/toggle_dff` | `behavioral_toggle_dff.sv` | Double-colon `end : : TOGGLE_FLIP_FLOP_BLOCK` | ✅ Fixed |
| P0 | `basic_synchronous_logic/DFF` | `behavioral_dff.sv` | Generate label mismatch; missing `end` | ✅ Fixed |
| P0 | `basic_synchronous_logic/Synchronizer/hand_shake_synchronizer` | `hand_shake_synchronizer.sv` | `src_rst`/`dst_rst` mismatch; undefined `N`; undefined `src_val` | ✅ Fixed |
| P0 | `basic_synchronous_logic/Counter` | `gray_code_counter.sv` | Undefined `ADDR`; `fifo_status` missing from ports | ✅ Fixed |
| P0 | `system_controller_unit` | `system_controller_unit.sv` | `module scu;` — missing port list parens | ✅ Fixed |
| P0 | `system_controller_unit/clock_generator` | `clock_generator.sv` | `&` instead of `*`; `quarter` undefined | ✅ Fixed |
| P0 | `wishbone` | `wish_bone_interface.sv` | `clk_i`/`rst_i` declared twice | ✅ Fixed |
| P1 | `crypto/sha256_hmac` | `sha256_hmac_sigma1.sv` | Module named `Sigma1` — does not follow naming convention; rename to `sha256_hmac_sigma1` | ✅ Fixed |
| P1 | `axim/axim_spi` | `axim_spi_master.sv` | Self-documented as "write/read operations not fully implemented" — incomplete state machine | ✅ Fixed |

---

## 3. Empty / Skeleton Files — Need Implementation

| Priority | Unit | File | Notes |
|----------|------|------|-------|
| P1 | `basic_synchronous_logic/dff` | `dff.sv` | Wrapper; `behavioral_dff` + `structural_dff` present | ✅ Complete |
| P1 | `basic_synchronous_logic/dff` | `structural_dff.sv` | Gate-level NAND/master-slave DFF | ✅ Complete |
| P1 | `basic_synchronous_logic/toggle_dff` | `toggle_flip_flop.sv` | T-FF wrapper over `behavioural_toggle_flip_flop` | ✅ Complete |
| P1 | `basic_synchronous_logic/toggle_dff` | `structural_toggle_dff.sv` | T-FF via D-FF + XOR feedback | ✅ Complete |
| P1 | `basic_synchronous_logic/shift_register` | `shift_register.sv` (module `left_shift_register`) | Parameterizable left-shift, load, serial-in/out | ✅ Complete |
| P1 | `basic_synchronous_logic/counter` | `binary_counter.sv` | Sync up-counter, load, active-low async reset | ✅ Complete |
| P1 | `basic_synchronous_logic/counter` | `binary_structural_counter.sv` | Ripple-carry T-FF chain | ✅ Complete |
| P2 | `axim/axim_gpio` | `gpio_controller.sv` | Empty skeleton — implement AXI4-Lite GPIO controller |
| P2 | `display/hdmi` | `hdmi.sv` | Empty — implement TMDS encoder + serialiser |
| P2 | `display/display_port` | `display_port.sv` | Empty skeleton |
| P2 | `display/vga` | `vga_controller.sv` | Empty skeleton |
| P2 | `display/vga` | `vga_syn_counters.sv` | Bare counter registers, no module wrapper or sync logic |
| P2 | `display/vga` | `vga_pixel_ram.sv` | Port list only, no body |
| P2 | `crypto/crc` | `crc.sv` | Empty — implement CRC (choose polynomial set) |
| P2 | `crypto/sha256_hmac` | `sha256_hmac.sv` | Port list mostly empty; no sub-module connections |
| P2 | `crypto/sha256_hmac` | `sha256_hmac_w.sv` (`SHA256MAC_W`) | Empty parameter list and port list — implement message schedule |
| P3 | `avalon/avalon_memory_mapped` | — | No HDL files exist at all |
| P3 | `avalon/avalon_stream` | — | No HDL files exist at all |
| P3 | `fifo/fifo_read_buffer` | — | Placeholder files removed; HDL implementation pending (directory + files deleted) |
| P3 | `ethernet` | — | No `hdl/` directory — HVL only, no RTL |

---

## 4. Testbenches Missing — HDL Appears Functional

| Priority | Unit | Notes |
|----------|------|-------|
| P1 | `basic_combinational_logic/code/gray_code` | Encoder/decoder look complete; write encode↔decode round-trip TB |
| P1 | `basic_synchronous_logic/toggle_dff` | Fix bug first; then write TB for reset, toggle, no-toggle |
| P1 | `basic_synchronous_logic/DFF` | Fix bugs first; then write TB |
| P1 | `basic_synchronous_logic/shift_register` | Complete HDL first; then write TB |
| P2 | `axim/axim_bram` | Write TB with BRAM model: write/read round-trips, byte strobes |
| P2 | `axim/axim_fifo` | Write TB with FIFO model: AXI writes push, AXI reads pop, full/empty back-pressure |
| P2 | `axim/axim_i2c` | Write TB with I²C slave model (note: `sda` is `inout` — needs `wand` resolution) |
| P2 | `axim/axim_gpio` | Implement HDL first; then write TB |
| P2 | `axim/axim_uart` | Fix register file first; then write TX/RX loopback TB |
| P2 | `axim/axim_spi` | Complete state machine first; then write TB with SPI slave model |
| P2 | `axim/axim_sram` | Fix VHDL preamble first; then write TB with SRAM model |
| P2 | `axis/axis_buffer` | Write TB: full throughput, back-pressure, reset behaviour |
| P2 | `axis/axis_to_fifo` | Write TB: stream→FIFO, `fifo_full` back-pressure, `tlast` handling |
| P2 | `memory/simple_dual_port_memory` | Write TB: simultaneous read/write, address collision |
| P2 | `memory/true_dual_port_memory` | Write TB: both-port concurrent access |
| P2 | `display/seven_segment` | Write TB: verify 7-seg encoding 0–F, multiplexing frequency |
| P2 | `system_controller_unit/performance_counter` | Write TB: epoch rollover, zero-event epoch, continuous event |
| P2 | `crypto/units/common` | Write combined TB for `ch`, `maj`, `ror`, `shl`, `shr` against SHA-256 test vectors |
| P3 | `math/floating_point` | Audit all 4 ops; verify DPI-C linkage to SoftFloat compiles and `init()` is called |
| P3 | `wishbone/WishboneGenericMaster` | Audit state machine completeness; write TB with WB slave stub |
| P3 | `ahb/periph_top` | Write directed AHB TB: write/read each peripheral register, verify address decode boundaries |
| P3 | `display/hdmi` | Implement HDL first |
| P3 | `display/display_port` | Implement HDL first |
| P3 | `display/vga` | Complete HDL skeletons first |
| P3 | `crypto/sha256_hmac` | Complete implementation first; then verify against NIST SHA-256 vectors |
| P3 | `crypto/crc` | Implement first; then verify with CRC-32(`"123456789"`) = `0xCBF43926` |

---

## 5. Build / Naming / Path Issues

| # | Item | Status |
|---|------|--------|
| 1 | `asynchronous_fifo_filelist.mk`: counter dependency path `Counter/inc/Counter_filelist.mk` | ✅ Fixed — updated to `counter/inc/counter_filelist.mk` |
| 2 | `WhisboneArbiter` directory typo (missing `h`) | ✅ Already `WishboneArbiter` on disk |
| 3 | `axim/axim_master_bfm`: audit interface for completeness of all AXI4-Lite channel signals and read/write task implementations | ✅ Fixed — all 5 channels present; fixed `axim_arlock` width (3→1 bit), `{AXS{...}}` strobe bug → `{AXB{...}}`; added full signal init in `initialize_interface` |
| 4 | `run_uvm_units.sh`: convert CRLF to LF, make executable | ✅ Fixed |
| 5 | `basic_synchronous_logic/Counter` + `Counters` merged → `counter`; `DFF` → `dff`; `Synchronizer` → `synchronizer` | ✅ Fixed — all paths updated |
| 6 | `math/FloatingPoint` vs `math/floating_point` — decide: consolidate or remove the empty `FloatingPoint` directory | ✅ Fixed — `FloatingPoint/` was never tracked in git; only `floating_point/` exists |

---

## 6. Documentation Gaps

| # | Item | Status |
|---|------|--------|
| 0 | **Coding standards:** `iadtm_ip/doc/CODING_STANDARDS.md` — reference style based on `axis_to_axim_dma.sv`; 4-space indent widespread (mass-reformat deferred); 90-col soft limit | ✅ Created |
| 1 | `axim/axim_master_bfm`: document each task/method (`axim_write`, `axim_read`, etc.) | ✅ Fixed — all 4 tasks documented in unit README (initialize_interface, axi4_lite_single_register_write/read, axi4_burst_write/read) |
| 2 | `math/floating_point`: document custom float struct fields (sign, exponent, mantissa widths); confirm whether IEEE 754 or custom | ✅ Fixed — structs corrected to IEEE 754 (fp32_s: 1+8+23, fp64_s: 1+11+52, fp128_s: 1+15+112); README updated |
| 3 | `display/vga`: document pixel clock source strategy (PLL or direct) | ✅ Fixed — pixel clock section added to VGA README; strategy: external PLL (MMCM on Xilinx, altpll on Altera), 25.175 MHz for 640×480@60 Hz |
| 4 | `ahb`: verify `ahb_hdl_pkg.sv` covers AHB4/AHB5 extensions (HNONSEC, HEXCL) | ✅ Fixed — added `ahb_hnonsec_e`, `ahb_hexcl_e`, `ahb_hmastlock_e` enums to ahb_hdl_pkg.sv |
| 5 | `apb`: verify `apb_hdl_pkg.sv` covers all APB4 signal types (PPROT, PSTRB, PSLVERR) | ✅ Fixed — PPROT (`apb_protection_t`) and PSLVERR (`apb_error_t`) already present; added `apb_strobe_t` (PSTRB, 4-bit default for 32-bit bus) |

---

## 7. Unit Maturity Summary (Post-Audit)

| Tier | Unit | State |
|------|------|-------|
| ✅ A — Usable | `cpu/mips32_1` | Active development, UVM passing |
| ✅ A — Usable | `ahb/ahb_arbiter` | Full UVM scaffolding |
| ✅ A — Usable | `fifo/fifo_asynchronous` | Filelist fixed, functionally complete |
| ✅ A — Usable | `basic_synchronous_logic/dff` | Complete — behavioral + structural, TB registered |
| ✅ A — Usable | `basic_synchronous_logic/counter` | Complete — `counter`, `binary_behavioral_counter`, `binary_counter`, `binary_structural_counter`, `gray_code_counter`; TB present |
| ✅ A — Usable | `basic_synchronous_logic/synchronizer/two_stage_synchronizer` | Complete + TB |
| ✅ A — Usable | `basic_synchronous_logic/synchronizer/hand_shake_synchronizer` | Complete |
| ✅ A — Usable | `basic_synchronous_logic/edge_detect` | Complete + TB |
| ✅ A — Usable | `axis/axis_to_axim_dma` | TB complete |
| 🔧 B — Functional, debt | `axim/axim_bram` | HDL present, no TB |
| 🔧 B — Functional, debt | `axim/axim_fifo` | HDL present, no TB |
| 🔧 B — Functional, debt | `axim/axim_i2c` | HDL present, no TB |
| 🔧 B — Functional, debt | `axis/axis_buffer` | HDL present, no TB |
| 🔧 B — Functional, debt | `axis/axis_to_fifo` | HDL present, no TB |
| 🔧 B — Functional, debt | `fifo/fifo_to_axis` | HDL present, TB registered |
| 🔧 B — Functional, debt | `fifo/fifo_to_bram` | HDL present, TB registered |
| 🔧 B — Functional, debt | `fifo/fifo_to_axim` | HDL present, TB registered |
| 🔧 B — Functional, debt | `memory/simple_dual_port_memory` | HDL present, no TB |
| 🔧 B — Functional, debt | `memory/true_dual_port_memory` | HDL present, no TB |
| 🔧 B — Functional, debt | `math/floating_point` | 4 ops present, DPI-C unverified |
| 🔧 B — Functional, debt | `display/seven_segment` | HDL present, no TB |
| 🔧 B — Functional, debt | `crypto/units/common` | All 5 primitives present, no TB |
| 🔧 B — Functional, debt | `wishbone/WishboneGenericMaster` | HDL present, completeness uncertain |
| ⚠️ C — Buggy | `axim/axim_uart` | `axim_uart_registers.sv` missing `module` keyword |
| ⚠️ C — Buggy | `axim/axim_sram` | VHDL preamble in `.sv` file |
| ⚠️ C — Buggy | `axim/axim_spi` | Incomplete state machine (self-documented) |
| ⚠️ C — Buggy | `basic_synchronous_logic/toggle_dff` | Double-colon parse error |
| ⚠️ C — Buggy | `basic_synchronous_logic/dff` | Generate block label mismatch |
| ⚠️ C — Buggy | `basic_synchronous_logic/synchronizer/hand_shake_synchronizer` | Multiple port/body mismatches |
| ⚠️ C — Buggy | `basic_synchronous_logic/counter` (`gray_code_counter`) | Undefined param/port |
| ⚠️ C — Buggy | `system_controller_unit` | Missing port list parens |
| ⚠️ C — Buggy | `system_controller_unit/clock_generator` | Wrong operator, undefined variable |
| ⚠️ C — Buggy | `wishbone` (interface) | Duplicate signal declarations |
| ❌ D — Placeholder | `basic_synchronous_logic/dff` | Empty files |
| ❌ D — Placeholder | `basic_synchronous_logic/shift_register` | Truncated port list, no body |
| ❌ D — Placeholder | `basic_synchronous_logic/counter` (structural/gray) | Empty or broken |
| ❌ D — Placeholder | `axim/axim_gpio` | Empty skeleton |
| ❌ D — Placeholder | `display/hdmi` | Empty |
| ❌ D — Placeholder | `display/display_port` | Empty skeleton |
| ❌ D — Placeholder | `display/vga` | Skeletons only |
| ❌ D — Placeholder | `crypto/crc` | Empty |
| ❌ D — Placeholder | `crypto/sha256_hmac` (top + W) | Empty port lists |
| ❌ D — Placeholder | `avalon/avalon_memory_mapped` | No HDL at all |
| ❌ D — Placeholder | `avalon/avalon_stream` | No HDL at all |
| ❌ D — Placeholder | `fifo/fifo_read_buffer` | Placeholder files removed; HDL implementation pending |
| ❌ D — Placeholder | `graphics/sprite_engine` | HDL stub only (`sprite_engine.sv` empty); TB present |
| ❌ D — Placeholder | `ethernet` | No `hdl/` directory |

---

## 8. Suggested Work Order

1. **Fix all P0 compile errors** (Section 2) — these block every `make` invocation
2. **Fix `run_uvm_units.sh`** — unblocks regression automation
3. **Add missing testbenches for Tier B units** (Section 4, P2) — highest ROI
4. **Implement empty P1 `basic_synchronous_logic` files** (Section 3) — foundational primitives
5. **Implement P2 display/VGA HDL** — visual demonstration value
6. **Complete `crypto/sha256_hmac`** — algorithm completeness
7. **Fill P3 placeholder units** as bandwidth allows

---

## 9. SoC Feature Addition Roadmap

This section tracks where features **can and should be added** for the 4-core MIPS SoC prototype, ordered by prototype phase and implementation risk. Each entry links to the primary file(s) to modify.

### Phase 1 — Must-Have (Bring-Up Blockers)

| Priority | Feature | Primary File(s) | Why Now | Effort | Risk | Status |
|----------|---------|----------------|---------|--------|------|--------|
| 1 | **Boot ROM: map MIPS reset vector** `0x1FC0_0000` | `iadtm_ip/units/cpu/mips32_1x4/hdl/ahb_decoder.sv` | CPU faults on reset before any code executes | ~2 h | Low | ❌ |
| 2 | **Boot ROM: replace NOP stub with UART banner + DDR probe** | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` | No external visibility of CPU execution without this | ~4 h | Low | ❌ |
| 3 | **UART TX/RX wired to top-level ports** | Both `fpga_top.sv` above; `syn/*.xdc` / `syn/*.qsf` for pin assignments | `uart0_txd`/`uart0_rxd` exist in `periph_top` but never exit the chip | ~2 h | Low | ❌ |
| 4 | **UART RX path completion + interrupt wiring** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | RX stored but disconnected; no interactive console without this | ~3 h | Low | ❌ |
| 5 | **DDR Port 1 (CPU D-bus) stress validation** | `iadtm_fpga/Xilinx/XCK70T/hdl/ddr_arb.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/ddr_arb.sv` | 256→32 bit width conversion corner cases untested | ~6 h | Med | ❌ |
| 6 | **Clock/reset synchronizer documentation + synchronizer insertion** | Both `fpga_top.sv` | CPU and PCIe run in independent domains; hidden metastability risk | ~3 h | Med | ❌ |
| 7 | **`run_uvm_units.sh` fix** (CRLF, chmod, variable naming) | `iadtm_ip/run_uvm_units.sh` | CI regression gate completely broken | ~1 h | Low | ❌ |

### Phase 2 — Should-Have (Full SoC Functionality)

| Priority | Feature | Primary File(s) | Why | Effort | Risk | Status |
|----------|---------|----------------|-----|--------|------|--------|
| 8 | **Interrupt controller** (timer, UART RX → CPU CP0) | New module; `iadtm_fpga/*/hdl/fpga_top.sv` | `timer0_irq` exists in `periph_top` but is unrouted to CPU | ~8 h | High | ❌ |
| 9 | **GPIO exposure to package pins** | Both `fpga_top.sv`; XDC/QSF pin files | `gpio_in` tied to 0; no debug I/O | ~3 h | Low | ❌ |
| 10 | **PCIe loopback TLP decoder + completion generator** | Both `fpga_top.sv`; `ddr_arb.sv` Port 2 | PCIe DMA port fully stubbed; needed for host-driven testing | ~14 h | High | ❌ |
| 11 | **Timer auto-reload + programmable baud rate register** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | Interval timing and alternative baud rates needed for diagnostics | ~3 h | Low | ❌ |
| 12 | **Reset sequencing controller** (MIG → PCIe → CPU) | Both `fpga_top.sv` | No explicit power-on sequencing; DDR calibration may silently fail | ~4 h | Med | ❌ |
| 13 | **AHB-to-APB bridge** | `iadtm_ip/units/apb/` (new module) | Required if >3 low-speed peripherals need APB | ~6 h | Med | ❌ |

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

## 10. Board Integration Checklist

Status key: ✅ Complete &nbsp;|&nbsp; 🔧 Partial &nbsp;|&nbsp; ❌ Not started

### Xilinx — XC7K70T (Vivado 2023.2)

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of MIG `ui_clk` (MMCM) | `fpga_top.sv` | ❌ | CPU currently locked to DDR PHY clock |
| 2 | Reset synchronizer on all clock domain boundaries | `fpga_top.sv` | ❌ | |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ❌ | |
| 4 | UART TX/RX top-level ports + XDC pin assignment | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 5 | GPIO `[15:0]` to pins (debug LEDs / buttons) | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 6 | DDR Port 1 (CPU) read/write correctness | `ddr_arb.sv` | 🔧 | Wired but untested; 256→32-bit corner cases |
| 7 | DDR Port 2 (PCIe DMA) TLP decoder | `ddr_arb.sv`, `fpga_top.sv` | ❌ | Fully stubbed |
| 8 | PCIe BAR0 memory-read/write loopback | `fpga_top.sv` | ❌ | |
| 9 | LED heartbeat + DDR/PCIe/CPU status | `fpga_top.sv` | 🔧 | Basic LEDs present; no CPU activity LED |
| 10 | Timing closure (no unconstrained clocks) | `syn/*.xdc` | ❌ | Validate after CDC insertion |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ❌ | |
| 12 | Clean `make synth && make pnr && make bit` | `Makefile`, `build.tcl` | 🔧 | Flow exists; verify after HDL fixes |

### Altera — EP4CGX75 (Quartus Prime 18.0)

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of ALTMEMPHY output | `fpga_top.sv` | ❌ | CPU locked to DDR PHY; needs PLL stage |
| 2 | `ddr_local_async_bridge` CDC correctness | `ddr_local_async_bridge.sv` | 🔧 | Exists; formal CDC review needed |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ❌ | Same decoder as Xilinx target |
| 4 | UART TX/RX top-level ports + QSF pin assignment | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 5 | GPIO `[15:0]` to pins | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 6 | DDR Avalon-MM Port 1 (CPU) correctness | `ddr_arb.sv` | 🔧 | 64→32-bit + 2× CDC crossings; needs stress test |
| 7 | DDR Avalon-MM Port 2 (PCIe DMA) | `ddr_arb.sv`, `fpga_top.sv` | ❌ | Fully stubbed |
| 8 | PCIe Gen1 ×4 BAR0 loopback (Avalon-ST TLP) | `fpga_top.sv` | ❌ | |
| 9 | LED heartbeat + status | `fpga_top.sv` | 🔧 | Basic LEDs present |
| 10 | Timing closure | `syn/*.qsf` / Fitter reports | ❌ | |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ❌ | |
| 12 | Clean `make synth && make fit && make bit` | `Makefile` | 🔧 | Flow exists; verify after HDL fixes |
