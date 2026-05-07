# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of commits (Rev 0.9: directed testbenches added for `ahb/periph_top` and all
four `math/floating_point` sub-modules — `add_subtract`, `compare`, `divide`, `multiply`;
Section 2 cleaned up to reflect pre-existing TBs that were incorrectly listed as missing).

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

## 1. Empty / Skeleton Files — Need Implementation

The vast majority of items previously listed here gained real bodies during the
0.5/0.6 commit batches. The remaining truly-empty files are concentrated in
`basic_combinational_logic/unary` (the seven `behavioral_unary_*.sv` operators
exist as 0-byte stubs) and one graphics skeleton.

| Priority | Unit | File | Notes |
|----------|------|------|-------|
| P2 | `basic_combinational_logic/unary` | `behavioral_unary_and.sv`, `behavioral_unary_nand.sv`, `behavioral_unary_nor.sv`, `behavioral_unary_nxor.sv`, `behavioral_unary_or.sv`, `behavioral_unary_xnor.sv`, `behavioral_unary_xor.sv` | All seven files are 0 bytes — implement reduction operators with the existing logical-gate pattern |
| P2 | `graphics/sprite_engine` | `sprite_engine.sv` | 29-line skeleton stub committed in `28da457`; needs body + connection to graphics pipeline |

The following entries from earlier revisions are now resolved (kept here briefly
for traceability):

- `axim/axim_gpio/gpio_controller.sv` — body present (162 lines).
- `display/hdmi/hdmi.sv` — body present (137 lines); TMDS pipeline still needs vendor SerDes.
- `display/display_port/display_port.sv` — body present (245 lines); link training is the remaining gap.
- `display/vga/{vga_controller,vga_syn_counters,vga_pixel_ram}.sv` — bodies present; `vga_syn_counters` directed TB landed in Rev 0.6.
- `crypto/crc/crc.sv` — body present (107 lines).
- `crypto/sha256_hmac/sha256_hmac.sv` — body present (145 lines); end-to-end NIST-vector verification remains.
- `avalon/avalon_memory_mapped/hdl/avalon_memory_mapped.sv` — 106 lines.
- `avalon/avalon_stream/hdl/avalon_stream.sv` — 116 lines.
- `ethernet/hdl/ethernet_mac.sv` — 286 lines; standalone directed TB landed in Rev 0.6.
- `fifo/fifo_read_buffer` — directory and placeholder files removed (Rev 0.3 cleanup).

---

## 2. Testbenches Missing — HDL Appears Functional

Items struck through landed in Rev 0.6 verification coverage normalization
or in earlier 0.5 work. Items in P3 marked "implement first" have since had
HDL written but still need real verification.

| Priority | Unit | Notes |
|----------|------|-------|
| ~~P1~~ | ~~`basic_combinational_logic/code/gray_code`~~ | ✅ Pre-existing: `gray_code_tb.sv` (79 lines) already present |
| ~~P1~~ | ~~`basic_synchronous_logic/toggle_dff`~~ | ✅ Pre-existing: `toggle_dff_tb.sv` (124 lines) already present |
| ~~P1~~ | ~~`basic_synchronous_logic/DFF`~~ | ✅ Pre-existing: `dff_tb.sv` (163 lines) already present |
| ~~P1~~ | ~~`basic_synchronous_logic/shift_register`~~ | ✅ Pre-existing: `left_shift_register_tb.sv` (168 lines) already present |
| ~~P2~~ | ~~`axim/axim_bram`~~ | ✅ Pre-existing: `axim_bram_tb.sv` (292 lines) already present |
| ~~P2~~ | ~~`axim/axim_fifo`~~ | ✅ Pre-existing: `axim_to_fifo_tb.sv` (319 lines) already present |
| ~~P2~~ | ~~`axim/axim_i2c`~~ | ✅ Pre-existing: `axim_i2_c_master_tb.sv` (287 lines) already present |
| ~~P2~~ | ~~`axim/axim_gpio`~~ | ✅ Rev 0.8: `gpio_controller_tb.sv` added (AXI4-Lite write/read, OUTPUT_ENABLE→gpio_oe, INPUT_DATA capture, byte-strobe) |
| ~~P2~~ | ~~`axim/axim_uart`~~ | ✅ Pre-existing: `axim_uart_tb.sv` (165 lines) already present |
| ~~P2~~ | ~~`axim/axim_spi`~~ | ✅ Pre-existing: `axim_spi_master_tb.sv` (127 lines) already present |
| ~~P2~~ | ~~`axim/axim_sram`~~ | ✅ Rev 0.8: `sram_memory_interface_tb.sv` added (SRAM tri-state model, read/write cycle, addr/clk pass-through) |
| ~~P2~~ | ~~`axis/axis_buffer`~~ | ✅ Pre-existing: `axis_buffer_tb.sv` (131 lines) already present |
| ~~P2~~ | ~~`axis/axis_to_fifo`~~ | ✅ Pre-existing: `axis_to_fifo_tb.sv` (284 lines) already present |
| ~~P2~~ | ~~`memory/simple_dual_port_memory`~~ | ✅ Pre-existing: `simple_dual_port_memory_tb.sv` (367 lines) already present |
| ~~P2~~ | ~~`memory/true_dual_port_memory`~~ | ✅ Pre-existing: `true_dual_port_memory_tb.sv` (520 lines) already present |
| ~~P2~~ | ~~`display/seven_segment`~~ | ✅ Pre-existing: `seven_segment_tb.sv` (169 lines) already present |
| ~~P2~~ | ~~`system_controller_unit/performance_counter`~~ | ✅ Rev 0.8: `performance_counter_tb.sv` added (dual-clock CDC TB, `EPOCH_LIMIT=100`; port-level only — `rtl_common.vh` still absent from workspace) |
| ~~P2~~ | ~~`crypto/units/common`~~ | ✅ Pre-existing: `common_tb.sv` (110 lines) already present |
| ~~P3~~ | ~~`math/floating_point`~~ | ✅ Rev 0.5: rewritten as IEEE 754 SP IP on `fixed_point` library; integrated into CP1 |
| ~~P3~~ | ~~`math/floating_point/add_subtract`~~ | ✅ Rev 0.9: `floating_point_add_subtract_tb.sv` added (T1–T8: normal ops, zero identity, Inf, NaN→invalid) |
| ~~P3~~ | ~~`math/floating_point/compare`~~ | ✅ Rev 0.9: `floating_point_compare_tb.sv` added (T1–T8: gt/eq/lt, ±0 equality, sign rules, NaN→unordered) |
| ~~P3~~ | ~~`math/floating_point/divide`~~ | ✅ Rev 0.9: `floating_point_divide_tb.sv` added (T1–T8: normal, negative, 1/0→div_by_zero, Inf/Inf→invalid) |
| ~~P3~~ | ~~`math/floating_point/multiply`~~ | ✅ Rev 0.9: `floating_point_multiply_tb.sv` added (T1–T8: normal, sign, fraction, Inf×0→invalid) |
| ~~P3~~ | ~~`wishbone/wishbone_generic_master`~~ | ✅ Rev 0.8: `wishbone_generic_master_tb.sv` added (verifies no X/Z on outputs in-reset; slave ack/stall/error sequences) |
| ~~P3~~ | ~~`wishbone/wishbone_arbiter`~~ | ✅ Rev 0.6: directed TB added (combinational address decoder) |
| ~~P3~~ | ~~`ahb/periph_top`~~ | ✅ Rev 0.9: `periph_top_tb.sv` added (AHB write/read, GPIO data+dir+in, UART_DIV, Timer IRQ fire and disable) |
| P3 | `display/hdmi` | HDL present (137 lines); TMDS serializer needs vendor OSERDESE2 / ALTLVDS_TX before TB |
| P3 | `display/display_port` | HDL present (245 lines); link training stub; defer until after Phase 3 |
| ~~P3~~ | ~~`display/vga/vga_syn_counters`~~ | ✅ Rev 0.6: 640×480 directed TB added; remaining `vga_controller`/`vga_pixel_ram` still need TBs |
| ~~P3~~ | ~~`crypto/sha256_hmac`~~ | ✅ Rev 0.8: `sha256_hmac_tb.sv` added (NIST SHA-256 vectors: empty → `e3b0c442…`, "abc" → `ba7816bf…`; done-timing check; back-to-back) |
| ~~P3~~ | ~~`crypto/crc`~~ | ✅ Rev 0.8: `crc_tb.sv` added (CRC-32(`"123456789"`) = `0xCBF43926`; mid-stream init; back-to-back; `crc_valid` timing) |
| ~~P3~~ | ~~`basic_synchronous_logic/synchronizer/hand_shake_synchronizer`~~ | ✅ Rev 0.6: directed TB added |
| ~~P3~~ | ~~`ethernet/ethernet_mac`~~ | ✅ Rev 0.6: standalone directed TB added (UVM HVL still blocked on missing `rtl_common.vh`) |

---

## 3. Unit Maturity Summary

| Tier | Unit | State |
|------|------|-------|
| ✅ A — Usable | `cpu/mips32_1` | Active development at Rev 4.8 (CP0 MIPS32r2 8-bit `{rd, sel}` addressing, MMU, FP IP, UVM passing 288/288) |
| ✅ A — Usable | `cpu/mips32_1/memory_management_unit` | 16-entry fully-associative TLB, kseg0/kseg1 direct mapping, complete UVM agent (6 tests, scoreboard, coverage) |
| ✅ A — Usable | `cpu/mips32_1/coprocessor_1` | FCSR/FIR support via CFC1/CTC1; integrated `floating_point` IP for SP arithmetic |
| ✅ A — Usable | `ahb/ahb_arbiter` | Full UVM scaffolding |
| ✅ A — Usable | `fifo/fifo_asynchronous` | Filelist fixed, functionally complete |
| ✅ A — Usable | `basic_synchronous_logic/dff` | Complete — behavioral + structural, TB registered |
| ✅ A — Usable | `basic_synchronous_logic/counter` | Complete — `counter`, `binary_behavioral_counter`, `binary_counter`, `binary_structural_counter`, `gray_code_counter`; TB present |
| ✅ A — Usable | `basic_synchronous_logic/synchronizer/two_stage_synchronizer` | Complete + TB |
| ✅ A — Usable | `basic_synchronous_logic/synchronizer/hand_shake_synchronizer` | Complete + TB (Rev 0.6) |
| ✅ A — Usable | `basic_synchronous_logic/edge_detect` | Complete + TB |
| ✅ A — Usable | `axis/axis_to_axim_dma` | TB complete |
| ✅ A — Usable | `math/floating_point` | IEEE 754 SP IP on `fixed_point` library; integrated into CP1 (Rev 0.5) |
| ✅ A — Usable | `wishbone/wishbone_arbiter` | Combinational address decoder + directed TB (Rev 0.6) |
| 🔧 B — Functional, debt | `axim/axim_uart` | HDL fixed; pre-existing `axim_uart_tb.sv` (165 lines) |
| 🔧 B — Functional, debt | `axim/axim_sram` | HDL fixed; directed TB added Rev 0.8 (`sram_memory_interface_tb.sv`) |
| 🔧 B — Functional, debt | `axim/axim_spi` | HDL fixed; pre-existing `axim_spi_master_tb.sv` (127 lines) |
| 🔧 B — Functional, debt | `axim/axim_bram` | HDL present; pre-existing `axim_bram_tb.sv` (292 lines) |
| 🔧 B — Functional, debt | `axim/axim_fifo` | HDL present; pre-existing `axim_to_fifo_tb.sv` (319 lines) |
| 🔧 B — Functional, debt | `axim/axim_i2c` | HDL present; pre-existing `axim_i2_c_master_tb.sv` (287 lines) |
| 🔧 B — Functional, debt | `axim/axim_gpio` | HDL present (162 lines); directed TB added Rev 0.8 (`gpio_controller_tb.sv`) |
| 🔧 B — Functional, debt | `axis/axis_buffer` | HDL present; pre-existing `axis_buffer_tb.sv` (131 lines) |
| 🔧 B — Functional, debt | `axis/axis_to_fifo` | HDL present; pre-existing `axis_to_fifo_tb.sv` (284 lines) |
| 🔧 B — Functional, debt | `fifo/fifo_to_axis` | HDL present, TB registered |
| 🔧 B — Functional, debt | `fifo/fifo_to_bram` | HDL present, TB registered |
| 🔧 B — Functional, debt | `fifo/fifo_to_axim` | HDL present, TB registered |
| 🔧 B — Functional, debt | `memory/simple_dual_port_memory` | HDL present; pre-existing `simple_dual_port_memory_tb.sv` (367 lines) |
| 🔧 B — Functional, debt | `memory/true_dual_port_memory` | HDL present; pre-existing `true_dual_port_memory_tb.sv` (520 lines) |
| 🔧 B — Functional, debt | `display/seven_segment` | HDL present; pre-existing `seven_segment_tb.sv` (169 lines) |
| 🔧 B — Functional, debt | `display/vga` | All 3 RTL files have bodies; `vga_syn_counters` directed TB added in Rev 0.6; `vga_controller` and `vga_pixel_ram` TBs still missing |
| 🔧 B — Functional, debt | `display/hdmi` | HDL 137 lines; TMDS serializer needs vendor SerDes; no TB |
| 🔧 B — Functional, debt | `display/display_port` | HDL 245 lines; link training stub; no TB |
| ✅ A — Usable | `crypto/crc` | HDL 107 lines; directed TB added Rev 0.8 (CRC-32 NIST vectors) |
| ✅ A — Usable | `crypto/sha256_hmac` | HDL 145 lines; directed TB added Rev 0.8 (NIST SHA-256: empty + "abc" vectors) |
| 🔧 B — Functional, debt | `avalon/avalon_memory_mapped` | HDL 106 lines; directed TB added Rev 0.8 (`avalon_memory_mapped_tb.sv`); no Makefile/inc |
| 🔧 B — Functional, debt | `avalon/avalon_stream` | HDL 116 lines; directed TB added Rev 0.8 (`avalon_stream_tb.sv`); no Makefile/inc |
| 🔧 B — Functional, debt | `ethernet/ethernet_mac` | HDL 286 lines + standalone directed TB (Rev 0.6); UVM HVL blocked on `rtl_common.vh` |
| 🔧 B — Functional, debt | `basic_synchronous_logic/toggle_dff` | HDL complete; pre-existing `toggle_dff_tb.sv` (124 lines) |
| 🔧 B — Functional, debt | `basic_synchronous_logic/shift_register` | HDL stray-`;` fixed Rev 0.6; pre-existing `left_shift_register_tb.sv` (168 lines) |
| 🔧 B — Functional, debt | `system_controller_unit` | Compile fixed; Makefile stub; `performance_counter` directed TB added Rev 0.8 |
| 🔧 B — Functional, debt | `system_controller_unit/clock_generator` | Simulation-only (UVM macros, not synthesizable); deferred |
| 🔧 B — Functional, debt | `system_controller_unit/performance_counter` | CDC design; directed TB added Rev 0.8 (`performance_counter_tb.sv`, `EPOCH_LIMIT=100`); `rtl_common.vh` still absent from workspace |
| ✅ A — Usable | `crypto/units/common` | All 5 primitives present; pre-existing `common_tb.sv` (110 lines) |
| ✅ A — Usable | `math/floating_point/add_subtract` | Directed TB added Rev 0.9 (`floating_point_add_subtract_tb.sv`; T1–T8) |
| ✅ A — Usable | `math/floating_point/compare` | Directed TB added Rev 0.9 (`floating_point_compare_tb.sv`; T1–T8 including NaN/±0) |
| ✅ A — Usable | `math/floating_point/divide` | Directed TB added Rev 0.9 (`floating_point_divide_tb.sv`; T1–T8 including div_by_zero) |
| ✅ A — Usable | `math/floating_point/multiply` | Directed TB added Rev 0.9 (`floating_point_multiply_tb.sv`; T1–T8 including Inf×0) |
| ❌ D — Placeholder | `wishbone/wishbone_generic_master` | 14-line stub; directed TB added Rev 0.8 (`wishbone_generic_master_tb.sv`, output-stability only; RTL body still empty) |
| ❌ D — Placeholder | `basic_combinational_logic/unary` | All 7 `behavioral_unary_*.sv` files are 0 bytes |
| ❌ D — Placeholder | `graphics/sprite_engine` | 29-line skeleton stub; TB present but exercises no logic |
| ❌ D — Placeholder | `fifo/fifo_read_buffer` | Directory and placeholder files removed (Rev 0.3); decision pending |

---

## 4. Suggested Work Order

1. **Implement `basic_combinational_logic/unary`** — all 7 `behavioral_unary_*.sv` files are 0 bytes; implement reduction operators first, then write TBs. Until then, no meaningful verification is possible for this unit.
2. **Resolve `system_controller_unit/performance_counter` `rtl_common.vh` dependency** — a port-level TB exists (Rev 0.8) but full functional simulation requires the missing header; track down or stub `rtl_common.vh`.
3. **Implement `wishbone/wishbone_generic_master` RTL body** — the directed TB (Rev 0.8) only exercises output stability on the current 14-line stub; the module needs a real Wishbone B4 master implementation before L1/L2 verification is meaningful.
4. **CPU exception infrastructure** — Status/Cause/EPC architectural semantics, exception vector dispatch, ERET; unblocks TLB-miss handling, SYSCALL/BREAK, and timer interrupts (see `cpu/mips32_1/README.md` Known Issues).
5. **SoC bring-up Phase 1** (Section 5) — boot ROM, UART RX/TX top-level wiring, DDR Port 1 stress validation. Nothing has landed here yet.

---

## 5. SoC Feature Addition Roadmap

This section tracks where features **can and should be added** for the 4-core MIPS SoC prototype, ordered by prototype phase and implementation risk. Each entry links to the primary file(s) to modify.

### Phase 1 — Must-Have (Bring-Up Blockers)

| Priority | Feature | Primary File(s) | Why Now | Effort | Risk | Status |
|----------|---------|----------------|---------|--------|------|--------|
| 1 | **Boot ROM: map MIPS reset vector** `0x1FC0_0000` | `iadtm_ip/units/cpu/mips32_1x4/hdl/ahb_decoder.sv` | CPU faults on reset before any code executes | ~2 h | Low | ✅ |
| 2 | **Boot ROM: replace NOP stub with UART banner + DDR probe** | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` | No external visibility of CPU execution without this | ~4 h | Low | ✅ |
| 3 | **UART TX/RX wired to top-level ports** | Both `fpga_top.sv` above; `syn/*.xdc` / `syn/*.qsf` for pin assignments | `uart0_txd`/`uart0_rxd` exist in `periph_top` but never exit the chip | ~2 h | Low | ✅ |
| 4 | **UART RX path completion + interrupt wiring** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | RX stored but disconnected; no interactive console without this | ~3 h | Low | ✅ |
| 5 | **DDR Port 1 (CPU D-bus) stress validation** | `iadtm_fpga/Xilinx/XCK70T/hdl/ddr_arb.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/ddr_arb.sv` | 256→32 bit width conversion corner cases untested | ~6 h | Med | ❌ |
| 6 | **Clock/reset synchronizer documentation + synchronizer insertion** | Both `fpga_top.sv` | CPU and PCIe run in independent domains; hidden metastability risk | ~3 h | Med | ✅ |

### Phase 2 — Should-Have (Full SoC Functionality)

| Priority | Feature | Primary File(s) | Why | Effort | Risk | Status |
|----------|---------|----------------|-----|--------|------|--------|
| 7 | **Interrupt controller** (timer, UART RX → CPU CP0) | New module; `iadtm_fpga/*/hdl/fpga_top.sv` | `timer0_irq` exists in `periph_top` but is unrouted to CPU | ~8 h | High | ❌ |
| 8 | **GPIO exposure to package pins** | Both `fpga_top.sv`; XDC/QSF pin files | `gpio_in` tied to 0; no debug I/O | ~3 h | Low | ❌ |
| 9 | **PCIe loopback TLP decoder + completion generator** | Both `fpga_top.sv`; `ddr_arb.sv` Port 2 | PCIe DMA port fully stubbed; needed for host-driven testing | ~14 h | High | ❌ |
| 10 | **Timer auto-reload + programmable baud rate register** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | Interval timing and alternative baud rates needed for diagnostics | ~3 h | Low | ❌ |
| 11 | **Reset sequencing controller** (MIG → PCIe → CPU) | Both `fpga_top.sv` | No explicit power-on sequencing; DDR calibration may silently fail | ~4 h | Med | ❌ |
| 12 | **AHB-to-APB bridge** | `iadtm_ip/units/apb/` (new module) | Required if >3 low-speed peripherals need APB | ~6 h | Med | ❌ |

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
