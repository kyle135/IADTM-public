# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of audit commits (build-system fixes, testbench additions, and unit READMEs).

Legend: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Buggy

---

## 1. Completed in Most Recent Commit Batch

| # | Work Item |
|---|-----------|
| 1 | Build system: all snake_case filelist path fixes (`gray_code`, `hand_shake_synchronizer`, `two_stage_synchronizer`, `memory`, `simple_dual_port_memory`, `true_dual_port_memory`) |
| 2 | Build system: VIP `include` → `-include` (optional) for `axis_to_fifo`, `cache`, `fifo_to_axim`, `fifo_to_axis`, `fifo_to_bram`, `memory` Makefiles |
| 3 | Build system: HVL directory variables and `ALL_VERILOG_HVL_FILES` added to `fifo_to_axim`, `fifo_to_axis`, `fifo_to_bram`, `simple_dual_port_memory`, `true_dual_port_memory`, `hand_shake_synchronizer`, `two_stage_synchronizer` filelists |
| 4 | `axis/axis_to_axim_dma`: testbench complete — AXI4 slave model (AW/W/B), 4-burst directed test, back-pressure via `wready` |
| 5 | `graphics/SpriteEngine`: testbench rewritten — Wishbone B3 BFM tasks, combinational stub DUT, full test sequence with poll loop |
| 6 | `basic_synchronous_logic/Counter`: new `counter_tb.sv` covering `counter` and `behaviouralPointer_xN` |
| 7 | `basic_synchronous_logic/Synchronizer/two_stage_synchronizer`: new `two_stage_synchronizer_tb.sv` |
| 8 | `basic_synchronous_logic/edge_detect`: new `edge_detect_tb.sv` for both behavioural modules |
| 9 | `display/vga`: `bit_map_sequence_item.svh` fully rewritten — correct UVM class, 11 constraints, `do_copy`/`do_compare`/`convert2string` |
| 10 | README.md added for ~40 units (all audited units now documented) |

---

## 2. Compile Errors — Must Fix Before Any `make` Run Succeeds

| Priority | Unit | File | Bug |
|----------|------|------|-----|
| P0 | `axim/axim_uart` | `axim_uart_registers.sv` | Missing `module` keyword on first line; missing commas between parameter declarations |
| P0 | `axim/axim_sram` | `sram_memory_interface.sv` | VHDL `library IEEE; use IEEE.STD_LOGIC_1164.ALL;` preamble in a `.sv` file — invalid syntax |
| P0 | `basic_synchronous_logic/toggle_dff` | `behavioral_toggle_dff.sv` | `end : : TOGGLE_FLIP_FLOP_BLOCK` — double colon causes parse error; remove extra colon |
| P0 | `basic_synchronous_logic/DFF` | `behavioral_dff.sv` | Generate block closing label mismatch (`ACTIVE_HIGH_SYNCHRONOUS_RESET_ENABLED_DFF_GENERATION` closes `SYNCHRONOUS_RESET_ENABLED_DFF_GENERATION`); missing `end` statements |
| P0 | `basic_synchronous_logic/Synchronizer/hand_shake_synchronizer` | `hand_shake_synchronizer.sv` | Port declares `src_rstn`/`dst_rstn` but body uses `src_rst`/`dst_rst` (undeclared); undefined parameter `N`; undefined `src_val`; `output reg` driven by both `assign` and procedural block |
| P0 | `basic_synchronous_logic/Counter` | `gray_code_counter.sv` | Parameter `ADDR` undefined (should be `WIDTH`); `fifo_status` used in body but absent from port list |
| P0 | `system_controller_unit` | `system_controller_unit.sv` | `module scu;` — missing port list parentheses; should be `module scu (...)` |
| P0 | `system_controller_unit/clock_generator` | `clock_generator.sv` | `&` used instead of `*` in duty cycle calc; `quarter` should be `quarter_cycle` |
| P0 | `wishbone` | `wish_bone_interface.sv` | `clk_i`/`rst_i` declared twice (both in port list and body) |
| P1 | `crypto/sha256_hmac` | `sha256_hmac_sigma1.sv` | Module named `Sigma1` — does not follow naming convention; rename to `sha256_hmac_sigma1` |
| P1 | `axim/axim_spi` | `axim_spi_master.sv` | Self-documented as "write/read operations not fully implemented" — incomplete state machine |

---

## 3. Empty / Skeleton Files — Need Implementation

| Priority | Unit | File | Notes |
|----------|------|------|-------|
| P1 | `basic_synchronous_logic/DFF` | `DFF.sv` | Empty — determine purpose and implement |
| P1 | `basic_synchronous_logic/DFF` | `structural_dff.sv` | Empty skeleton — implement gate-level DFF |
| P1 | `basic_synchronous_logic/toggle_dff` | `toggle_flip_flop.sv` | Empty — determine purpose |
| P1 | `basic_synchronous_logic/toggle_dff` | `structural_toggle_flip_flop.sv` | Port list only, no body — implement structural T-FF |
| P1 | `basic_synchronous_logic/shift_register` | `shift_register.sv` | Port list truncated mid-declaration (`input bit` with no signal name); no body |
| P1 | `basic_synchronous_logic/Counter` | `binary_counter.sv` | Empty (0 bytes) |
| P1 | `basic_synchronous_logic/Counter` | `binary_structural_counter.sv` | Header only — no ports, no body |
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
| P3 | `fifo/FIFOReadBuffer` | — | No HDL files exist at all |
| P3 | `ethernet` | — | No `hdl/` directory — HVL only, no RTL |
| P3 | `math/FloatingPoint` | — | No files — possible duplicate of `math/floating_point`; clarify or remove |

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
| 1 | `asynchronous_fifo_filelist.mk`: counter dependency path still uses `Counter/inc/Counter_filelist.mk` (capital C) — verify the actual file exists at that path | ❌ |
| 2 | `WhisboneArbiter` directory has a typo (missing `h`) — rename to `WishboneArbiter` | ❌ |
| 3 | `axim/axim_master_bfm`: audit interface for completeness of all AXI4-Lite channel signals and read/write task implementations | ❌ |
| 4 | `run_uvm_units.sh`: convert CRLF to LF, make executable, fix variable naming (lowercase declarations vs uppercase usage) | ❌ |
| 5 | `basic_synchronous_logic/Counter`: filelist `Counter_filelist.mk` path used in `asynchronous_fifo` — confirm it resolves at build time after snake_case migration | ❌ |
| 6 | `math/FloatingPoint` vs `math/floating_point` — decide: consolidate or remove the empty `FloatingPoint` directory | ❌ |

---

## 6. Documentation Gaps

| # | Item | Status |
|---|------|--------|
| 1 | `axim/axim_master_bfm`: document each task/method (`axim_write`, `axim_read`, etc.) | ❌ |
| 2 | `math/floating_point`: document custom float struct fields (sign, exponent, mantissa widths); confirm whether IEEE 754 or custom | ❌ |
| 3 | `display/vga`: document pixel clock source strategy (PLL or direct) | ❌ |
| 4 | `ahb`: verify `ahb_hdl_pkg.sv` covers AHB4/AHB5 extensions (HNONSEC, HEXCL) | ❌ |
| 5 | `apb`: verify `apb_hdl_pkg.sv` covers all APB4 signal types (PPROT, PSTRB, PSLVERR) | ❌ |

---

## 7. Unit Maturity Summary (Post-Audit)

| Tier | Unit | State |
|------|------|-------|
| ✅ A — Usable | `cpu/mips32_1` | Active development, UVM passing |
| ✅ A — Usable | `ahb/ahb_arbiter` | Full UVM scaffolding |
| ✅ A — Usable | `fifo/fifo_asynchronous` | Filelist fixed, functionally complete |
| ✅ A — Usable | `basic_synchronous_logic/Synchronizer/two_stage_synchronizer` | Complete + TB |
| ✅ A — Usable | `basic_synchronous_logic/edge_detect` | Complete + TB |
| ✅ A — Usable | `basic_synchronous_logic/Counter` (`counter`, `behaviouralPointer_xN`) | TB added |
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
| ⚠️ C — Buggy | `basic_synchronous_logic/DFF` | Generate block label mismatch |
| ⚠️ C — Buggy | `basic_synchronous_logic/Synchronizer/hand_shake_synchronizer` | Multiple port/body mismatches |
| ⚠️ C — Buggy | `basic_synchronous_logic/Counter` (`gray_code_counter`) | Undefined param/port |
| ⚠️ C — Buggy | `system_controller_unit` | Missing port list parens |
| ⚠️ C — Buggy | `system_controller_unit/clock_generator` | Wrong operator, undefined variable |
| ⚠️ C — Buggy | `wishbone` (interface) | Duplicate signal declarations |
| ❌ D — Placeholder | `basic_synchronous_logic/DFF` | Empty files |
| ❌ D — Placeholder | `basic_synchronous_logic/shift_register` | Truncated port list, no body |
| ❌ D — Placeholder | `basic_synchronous_logic/Counter` (structural/gray) | Empty or broken |
| ❌ D — Placeholder | `axim/axim_gpio` | Empty skeleton |
| ❌ D — Placeholder | `display/hdmi` | Empty |
| ❌ D — Placeholder | `display/display_port` | Empty skeleton |
| ❌ D — Placeholder | `display/vga` | Skeletons only |
| ❌ D — Placeholder | `crypto/crc` | Empty |
| ❌ D — Placeholder | `crypto/sha256_hmac` (top + W) | Empty port lists |
| ❌ D — Placeholder | `avalon/avalon_memory_mapped` | No HDL at all |
| ❌ D — Placeholder | `avalon/avalon_stream` | No HDL at all |
| ❌ D — Placeholder | `fifo/FIFOReadBuffer` | No HDL at all |
| ❌ D — Placeholder | `ethernet` | No `hdl/` directory |
| ❌ D — Placeholder | `math/FloatingPoint` | No files |

---

## 8. Suggested Work Order

1. **Fix all P0 compile errors** (Section 2) — these block every `make` invocation
2. **Fix `run_uvm_units.sh`** — unblocks regression automation
3. **Add missing testbenches for Tier B units** (Section 4, P2) — highest ROI
4. **Implement empty P1 `basic_synchronous_logic` files** (Section 3) — foundational primitives
5. **Implement P2 display/VGA HDL** — visual demonstration value
6. **Complete `crypto/sha256_hmac`** — algorithm completeness
7. **Fill P3 placeholder units** as bandwidth allows
