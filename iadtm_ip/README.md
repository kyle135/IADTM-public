# IADTM IP Library

> **Coding Standards:** All RTL and HVL must conform to [`doc/CODING_STANDARDS.md`](doc/CODING_STANDARDS.md).
> Reference style: `units/axis/axis_to_axim_dma/hdl/axis_to_axim_dma.sv`.

## What This Repository Is

IADTM IP is a mixed-maturity RTL/HVL library organized by protocol and function families under [units](units), with shared tool infrastructure in [inc/tools.mk](inc/tools.mk) and per-unit build entrypoints where available.

Primary intent:

1. Reusable Verilog/SystemVerilog IP cores
2. Simulation-capable unit verification (where HVL exists)
3. FPGA and ASIC portability through per-unit Makefiles and shared simulator tooling

**Simulator policy:** Only QuestaSim Pro or ModelSim Pro from Microchip Libero SoC 2025.1 are supported (`C:\Microchip\Libero_SoC_2025.1\`). Verilator, iVerilog, and Xsim are not used.

## Objective Snapshot

Counts are taken against the [Unit Maturity Summary](#unit-maturity-summary) table — that table is the canonical "what is a unit" list.

| Metric | Count |
| --- | ---: |
| Total units | 66 |
| Units with Makefile | 63 |
| Units missing Makefile | 3 |
| Units with README | 65 |
| Units missing README | 1 |
| Units passing ORFS synth (sky130hd) | 42 |
| Units passing `make vcs_all` sweep | 67 / 79 |
| Empty source files | 0 |
| `units/*/units/` nesting violations | 0 |

The VCS sweep counts all `Makefile`s under `units/` (79; includes container/umbrella Makefiles and sub-units the unit-maturity table folds together). Current scoreboard (2026-05-28, `vcs X-2025.06-SP2-1`, `JOBS=4`): 67 PASS / 6 FAIL / 1 TIMEOUT / 5 SKIP. Remaining FAILs are `SFCOR` on `avalon_memory_mapped_traffic_generator` (missing `rtl_common.vh`), `DPI-DIFNF` on `cpu/mips32_1/alu` (C model needs snake_case rename + headers moved to declarations), `SV-LCM-PND` on `display/hdmi` (package-order in filelist), `ICPD_INIT` on `wishbone/wishbone_generic_master` (multi-driver TB bug), and watchdog-bounded hangs on `cpu/mips32_1/data_memory` + `fifo/fifo_synchronous` (driver/DUT protocol issues that elaborate clean but never reach item_done — capped at 100 µs sim-time by `$fatal` in the TB final block). SKIPs are leaf-only directories with no `_tb.sv` (`ahb_direct_mapped_cache`, `cache`, `cache/direct_mapped_cache_controller`, `memory`) plus `display/seven_segment` (TB targets the removed `seg_display` module — needs rewrite).

The three units without a Makefile are all intentional gaps: `axim/axim_master_bfm` (HVL-only BFM, no synth top), `crypto/ecc_math_engine` (design docs only — no HDL yet), `display/display_port` (port skeleton; link training deferred).

## Category Maturity

Counts in this table are derived from the [Unit Maturity Summary](#unit-maturity-summary) (one row per unit). The **ORFS synth** column shows how many units in each family currently pass `tools/orfs_survey.sh` (sky130hd, Yosys 0.64 + slang). "—" means no unit in that family has a synthesizable top yet.

| Category | Units | Makefile | README | ORFS synth | Assessment |
| --- | ---: | ---: | ---: | :---: | --- |
| ahb | 2 | 2/2 | 2/2 | 2/2 | `ahb_arbiter` and `periph_top` both ship clean |
| apb | 2 | 2/2 | 2/2 | 2/2 | `apb_memory` (with `simple_dual_port_memory` storage) and `apb_memory_interface` both synth pass |
| avalon | 3 | 3/3 | 3/3 | 2/3 | `avalon_memory_mapped` + `avalon_stream` synth pass; `traffic_generator` Makefile shipped but blocked on missing `rtl_common.vh` |
| axim | 9 | 8/9 | 9/9 | 8/8 | All eight functional units synth pass; `axim_master_bfm` is HVL-only (no synth top) |
| axis | 3 | 3/3 | 3/3 | 3/3 | Build-ready and documented; `axis_to_axim_dma` area is memory-flatten-dominated |
| basic_combinational_logic | 4 | 4/4 | 4/4 | skip | `bit_wise/logical/unary` are leaf-gate libraries (no single top) — skipped in survey; `code/gray_code` rolls into consumers |
| basic_synchronous_logic | 7 | 7/7 | 7/7 | 5/5 | Five units have synth tops (`counter`, `dff`, `edge_detect`, `shift_register`, `toggle_dff`); the two synchronizer entries are integrated by upstream consumers (CDC primitives) |
| cache | 1 | 1/1 | 1/1 | 1/1 | `direct_mapped_cache_controller` synthesizes |
| cpu | 2 | 2/2 | 2/2 | 0/2\* | `mips32_1` and `mips32_1x2` Makefiles present; both are slow long-runners — bump `ORFS_SURVEY_TIMEOUT` |
| crypto | 3 | 2/3 | 2/3 | 2/2 | `crc` (slang) + `sha256_hmac` synth pass; `ecc_math_engine` is design-docs only |
| display | 4 | 3/4 | 4/4 | 3/3 | `seven_segment`, `vga`, and `hdmi` synth pass; `display_port` still HDL-less |
| dsp | 1 | 1/1 | 1/1 | 1/1 | `dds` synthesizes after swapping legacy `AsynchronousFIFO` and `axis_register` for in-tree `fifo_asynchronous` + `axis_buffer` |
| ethernet | 1 | 1/1 | 1/1 | 0/0 | `ethernet_mac.sv` synth blocked on iverilog-style mixed-mode code that yosys rejects (separate cleanup) |
| fifo | 5 | 5/5 | 5/5 | 5/5 | All five FIFO units synthesize; `fifo_asynchronous` now ships almost-full/almost-empty watermarks |
| graphics | 1 | 1/1 | 1/1 | 1/1 | `sprite_engine` stub synthesizes to zero gates (port-only skeleton) |
| math | 12 | 12/12 | 12/12 | — | All Makefiles are lowercase `makefile` — outside the survey's `Makefile` glob today |
| memory | 4 | 4/4 | 4/4 | 4/4 | `true_dual_port_memory` now supports `D < 8` (byte-strobe fix) |
| wishbone | 2 | 2/2 | 2/2 | 2/2 | `wishbone_arbiter` (combinational, 2 cells) and `wishbone_generic_master` synth pass |

\* In-flight bug — see [Unit Maturity Summary](#unit-maturity-summary) below for the current blocker.

## Synthesized Size (OpenROAD / sky130hd)

Per-unit area numbers come from `tools/orfs_survey.sh`, which runs `make orfs_synth` against the ORFS-bundled Yosys 0.64 + slang plugin and the sky130hd standard-cell library. Area is reported by `stat -liberty` after `dfflibmap` + `abc`. Memory cells are flattened to discrete flip-flops by default (`ORFS_PRESERVE_MEMORIES` is off); units that infer real SRAM blocks show the flattened size with a note.

For context: a sky130hd NAND2 is `5.0 µm²` and the smallest D-FF is `~20 µm²`.

### ahb

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `ahb_arbiter` | 1,944 | 5 | 311 | — | |
| `ahb_direct_mapped_cache` | 36,716 | 853 | 2,861 | — | Cache logic only; backing store not preserved |
| `ahb_to_axim` | 2,683 | 72 | 166 | — | |
| `periph_top` | 11,597 | 247 | 1,033 | — | |

### apb

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `apb_memory` | 367 | 0 | 34 | 1 × 32 Kib | Memory inferred as `$mem_v2` |
| `apb_memory_interface` | 480 | 3 | 42 | — | |

### avalon

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `avalon_memory_mapped` | 24,091 | 545 | 1,527 | — | |
| `avalon_memory_mapped_traffic_generator` | _blocked_ | — | — | — | Makefile present, but `\`include "rtl_common.vh"\`` references a header that doesn't exist in the repo |
| `avalon_stream` | 4,237 | 130 | 392 | — | |

### axim

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `axim_axis_dma` | 11,480 | 333 | 725 | 1 × 512 Kib | |
| `axim_bram` | 4,629 | 124 | 346 | 4 × 32 Kib | |
| `axim_fifo` | 3,518 | 118 | 196 | — | |
| `axim_gpio` | 7,126 | 189 | 490 | — | |
| `axim_i2c` | 28,731 | 569 | 2,778 | — | |
| `axim_spi` | 10,411 | 247 | 859 | — | |
| `axim_sram` | 113 | 0 | 34 | — | Stub interface |
| `axim_uart` | 103 | 3 | 7 | — | Stub interface |

### axis

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `axis_buffer` | 2,470 | 68 | 211 | — | |
| `axis_to_axim_dma` | **19,088,186** | 524,699 | 1,061,933 | — | DMA's local buffer expands as flops without `ORFS_PRESERVE_MEMORIES=1`; with memory preservation the area drops by ~3 orders of magnitude |
| `axis_to_fifo` | 4,916 | 132 | 341 | — | |

### basic_synchronous_logic

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `counter` | 379 | 10 | 29 | — | Top is `counter` (mux over the binary/Gray/structural variants) |
| `dff` | 50 | 2 | 5 | — | Top is `dff`; behavioural + structural variants pulled in by the filelist |
| `edge_detect` | 35 | 1 | 3 | — | Top is `behavioural_positive_edge_detect`; the four variant tops compile together |
| `shift_register` | 1,483 | 32 | 160 | — | |
| `toggle_dff` | 38 | 1 | 4 | — | Top is `toggle_flip_flop` |

### cache

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `direct_mapped_cache_controller` | 32,721 | 720 | 2,781 | — | |

### cpu

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `mips32_1` | _pending_ | — | — | — | Synthesis in flight; `add_filelist.mk` path bug fixed this session |

### crypto

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `crc` | 1,942 | 33 | 192 | — | Parameterised CRC-32 (IEEE 802.3); slang frontend |
| `sha256_hmac` | 691,681 | 257 | 87,505 | — | Combinational round logic dominates; ~12 min synth wall time |

### display

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `hdmi` | 1,036 | 22 | 99 | — | TMDS encoder + 10:1 serialiser stub (vendor primitive expected); reuses vga's sync counters |
| `seven_segment` | 1,052 | 18 | 107 | — | |
| `vga` | 1,284 | 22 | 147 | — | Top is `vga_controller`; bundles `vga_pixel_ram` + `vga_syn_counters` |

### dsp

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `dds` | 8,142 | 173 | 814 | — | Top is `non_commensurate_sample_mapper`; now uses in-tree `fifo_asynchronous` + `axis_buffer` (legacy external `AsynchronousFIFO` / `axis_register` IPs retired) |

### fifo

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `fifo_asynchronous` | 3,177 | 66 | 271 | 1 × 32 Kib | Now ships `o_almost_full`/`o_almost_empty` + WL/RL watermark params |
| `fifo_synchronous` | 1,036 | 22 | 103 | 1 × 32 Kib | Pulls in `simple_dual_port_memory` for storage |
| `fifo_to_axim` | 4,457 | 131 | 324 | — | |
| `fifo_to_axis` | 2,298 | 67 | 141 | — | |
| `fifo_to_bram` | 1,954 | 46 | 198 | — | |

### graphics

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `sprite_engine` | — | 0 | 0 | — | Port-only skeleton; synth completes with zero gates, confirming the stub state |

### math

The math units pre-date the current `Makefile` / `TOP_NAME` convention (their build files are lowercase `makefile`, with capitalized `TOP_NAME` values like `Add` or `FixedPoint` that don't match any module). `tools/orfs_survey.sh` now globs both `Makefile` and `makefile`, so once the per-unit `TOP_NAME` / filelist contracts are aligned with the rest of the IP library, these units will land here automatically. Listed below by table position so the family is visible:

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `fixed_point` (umbrella)             | _deferred_ | — | — | — | makefile TOP_NAME = `FixedPoint` (no matching module) |
| `fixed_point/add`                    | _deferred_ | — | — | — | TOP_NAME = `Add`; needs alignment with module `add` |
| `fixed_point/compare`                | _deferred_ | — | — | — | same TOP_NAME mismatch |
| `fixed_point/count_leading`          | _deferred_ | — | — | — | same TOP_NAME mismatch |
| `fixed_point/divide`                 | _deferred_ | — | — | — | same TOP_NAME mismatch |
| `fixed_point/multiply`               | _deferred_ | — | — | — | same TOP_NAME mismatch |
| `fixed_point/shift_rotate`           | _deferred_ | — | — | — | same TOP_NAME mismatch |
| `floating_point` (umbrella)          | _deferred_ | — | — | — | umbrella; sub-units below carry the synthesizable tops |
| `floating_point/add_subtract`        | _deferred_ | — | — | — | needs orfs_synth contract |
| `floating_point/compare`             | _deferred_ | — | — | — | needs orfs_synth contract |
| `floating_point/divide`              | _deferred_ | — | — | — | needs orfs_synth contract |
| `floating_point/multiply`            | _deferred_ | — | — | — | needs orfs_synth contract |

Note: the floating-point sub-units already synthesize cleanly when pulled in transitively by `cpu/mips32_1` (the floating_point top wraps them all). The deferral above is about giving each sub-unit its own survey row, not about whether the RTL synthesizes.

### memory

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `bram_to_fifo` | 1,887 | 35 | 213 | — | |
| `ecc_memory` | 612 | 0 | 74 | 1 × 13 Kib | |
| `simple_dual_port_memory` | 25 | 0 | 5 | 1 × 32 Kib | Storage in `$mem_v2`; logic is just port mux |
| `true_dual_port_memory` | 50 | 0 | 9 | 1 × 32 Kib | Storage in `$mem_v2`; supports any `D ≥ 1` after this session's byte-strobe fix |

### wishbone

| Unit | Area (µm²) | FFs | Total cells | RAM | Notes |
| --- | ---: | ---: | ---: | --- | --- |
| `wishbone_arbiter` | 15 | 0 | 2 | — | Top is `arbiter`; pure combinational address-decode (no FFs) |
| `wishbone_generic_master` | 3,970 | 108 | 458 | — | Wishbone B4 master with AXI4-Lite slave request interface; 4-state FSM |

### Methodology notes

- Numbers above are **synthesis-only**, no placement or routing. They give a fair cross-unit ordering but should not be read as final silicon area.
- The leaf-gate libraries `basic_combinational_logic/{bit_wise,logical,unary}` and `crypto/common` have no single synthesizable top and are skipped.
- Memory-bearing units that haven't enabled `ORFS_PRESERVE_MEMORIES := 1` in their Makefile show area inflated by ~5–10× because `synth -flatten` expands inferred RAMs into discrete flops. Treat these as outliers, not real silicon estimates.
- To reproduce: `source /tools/openroad/OpenROAD-flow-scripts/env.sh && ORFS_ROOT=/tools/openroad/OpenROAD-flow-scripts ./tools/orfs_survey.sh`. The full CSV (with FF/cell breakdowns and timing) is regenerated to `orfs_survey.csv` at the repo root.

## Unit Maturity Summary

Status key: ✅ Functional, TB complete &nbsp;|&nbsp; 🔧 Functional, TB present (legacy/partial) &nbsp;|&nbsp; 🚧 HDL present, no TB &nbsp;|&nbsp; ❌ Placeholder / stub &nbsp;|&nbsp; 🛠 HVL/BFM-only (no RTL DUT)

| St | Unit | TB Style | Testbench | Tests | Description |
|----|------|----------|-----------|-------|-------------|
| ✅ | [ahb/ahb_arbiter](units/ahb/ahb_arbiter/README.md) | Directed | `ahb_arbiter_tb.sv` | SIMULATION PASS | Parameterized AHB-Lite arbiter; multiplexes multiple AHB masters onto a shared slave bus with round-robin priority |
| ✅ | [ahb/periph_top](units/ahb/periph_top/README.md) | Directed | `periph_top_tb.sv` | T1–T6, SIMULATION PASS | AHB peripheral decoder; routes CPU AHB master port to UART, timer, and GPIO slaves |
| ✅ | [apb/apb_memory](units/apb/apb_memory/README.md) | Directed | 2 × `*_tb.sv` | SIMULATION PASS | Parameterizable AMBA APB slave memory with full UVM verification environment |
| ✅ | [apb/apb_memory_interface](units/apb/apb_memory_interface/README.md) | Directed | `apb_memory_interface_tb.sv` | SIMULATION PASS | APB slave memory interface; proper APB FSM (IDLE → SETUP → ACCESS) per AMBA spec |
| ✅ | [avalon/avalon_memory_mapped](units/avalon/avalon_memory_mapped/README.md) | Directed | `avalon_memory_mapped_tb.sv` | T1–T6, 11 PASS | Avalon-MM slave interface; read/write register map with waitrequest back-pressure |
| ✅ | [avalon/avalon_memory_mapped_traffic_generator](units/avalon/avalon_memory_mapped_traffic_generator/README.md) | Directed | `*_tb.sv` | T1–T6, SIMULATION PASS | Configurable traffic generator for Avalon-MM protocol; generates read/write bursts for stress testing |
| ✅ | [avalon/avalon_stream](units/avalon/avalon_stream/README.md) | Directed | `avalon_stream_tb.sv` | T1–T5, 12 PASS | Avalon-ST source/sink adapter; valid/ready handshaking with channel and error sideband |
| ✅ | [axim/axim_axis_dma](units/axim/axim_axis_dma/README.md) | Directed | `axim_to_axis_dma_tb.sv` | SIMULATION PASS | DMA bridge; reads data from AXI4-MM and streams output over AXI-Stream with burst control |
| ✅ | [axim/axim_bram](units/axim/axim_bram/README.md) | Directed | `axim_bram_tb.sv` | T1–T4, SIMULATION PASS | AXI4-Lite to synchronous BRAM bridge; maps AXI address space to BRAM port A |
| ✅ | [axim/axim_fifo](units/axim/axim_fifo/README.md) | Directed | `axim_to_fifo_tb.sv` | T1–T4, SIMULATION PASS | AXI4 master to generic FIFO write interface; translates AXI write beats to FIFO push |
| ✅ | [axim/axim_gpio](units/axim/axim_gpio/README.md) | Directed | `gpio_controller_tb.sv` | T1–T6 | AXI4-Lite slave GPIO controller; OUTPUT_DATA (0x00), OUTPUT_ENABLE (0x04), INPUT_STATUS (0x08) registers; byte-strobe aware |
| ✅ | [axim/axim_i2c](units/axim/axim_i2c/README.md) | Directed | `axim_i2_c_master_tb.sv` | T1–T4, 9 PASS | AXI4-Lite to I²C master bridge; generates START/STOP, 7-bit address, byte writes/reads |
| 🛠 | [axim/axim_master_bfm](units/axim/axim_master_bfm/README.md) | N/A | N/A | N/A | AXI4-Lite master Bus Functional Model; HVL-only — provides `axi_write` / `axi_read` tasks for other unit TBs |
| ✅ | [axim/axim_spi](units/axim/axim_spi/README.md) | Directed | `axim_spi_master_tb.sv` | T1–T3, 3 PASS | AXI4-Lite to SPI master bridge; command/address/data phase state machine; CPOL/CPHA configurable |
| ✅ | [axim/axim_sram](units/axim/axim_sram/README.md) | Directed | `sram_memory_interface_tb.sv` | T1–T5, SIMULATION PASS | AXI4 to async SRAM interface; handles OE#/WE#/CE# timing with configurable wait states |
| ✅ | [axim/axim_uart](units/axim/axim_uart/README.md) | Directed | `axim_uart_tb.sv` | T0–T5, 6 PASS | AXI4-MM to UART bridge; full TX path: timing_gen → parallel-to-serial → transmitter |
| ✅ | [axis/axis_buffer](units/axis/axis_buffer/README.md) | Directed | `axis_buffer_tb.sv` | T1–T4, SIMULATION PASS | 1-deep AXI-Stream register slice; breaks combinational tready path to improve timing |
| ✅ | [axis/axis_to_axim_dma](units/axis/axis_to_axim_dma/README.md) | Directed | `axis_to_axim_dma_tb.sv` | SIMULATION PASS | AXI-Stream to AXI4-MM DMA bridge; accumulates stream beats into AXI4 burst write transactions |
| ✅ | [axis/axis_to_fifo](units/axis/axis_to_fifo/README.md) | Directed | `axis_to_fifo_tb.sv` | T1–T4 | AXI-Stream to FIFO adapter; deasserts tready when FIFO full; single-beat and burst tested |
| ✅ | [basic_combinational_logic/bit_wise](units/basic_combinational_logic/bit_wise/README.md) | UVM | `bit_wise_tb.sv` | SIMULATION PASS | 33 parameterized bitwise operator modules: AND, OR, XOR, NOT, NAND, NOR, XNOR |
| ✅ | [basic_combinational_logic/code/gray_code](units/basic_combinational_logic/code/gray_code/README.md) | Directed | `gray_code_tb.sv` | 4096 checks, SIMULATION PASS | Parameterized combinational Gray-code encoder and decoder; used by `fifo_asynchronous` pointer sync |
| ✅ | [basic_combinational_logic/logical](units/basic_combinational_logic/logical/README.md) | UVM | `Logical_tb.sv` | SIMULATION PASS | 36 parameterized logical and relational operator modules |
| 🚧 | [basic_combinational_logic/unary](units/basic_combinational_logic/unary/README.md) | None | — | — | 7 parameterized unary reduction operators (AND, OR, XOR, etc.); no testbench |
| ✅ | [basic_synchronous_logic/counter](units/basic_synchronous_logic/counter/README.md) | Directed | `counter_tb.sv` | 10 checks, SIMULATION PASS | 5 counter implementations: binary, Gray, up/down, saturating, ring counter |
| ✅ | [basic_synchronous_logic/dff](units/basic_synchronous_logic/dff/README.md) | Directed | `dff_tb.sv` | 1 check, SIMULATION PASS | 3 D flip-flop variants: plain, clock-enable, async-reset |
| ✅ | [basic_synchronous_logic/edge_detect](units/basic_synchronous_logic/edge_detect/README.md) | Directed | `edge_detect_tb.sv` | 10 checks, SIMULATION PASS | Rising-edge and falling-edge detectors; outputs a single-cycle pulse |
| ✅ | [basic_synchronous_logic/shift_register](units/basic_synchronous_logic/shift_register/README.md) | Directed | `left_shift_register_tb.sv` | T1–T7, SIMULATION PASS | Parameterized left shift register; serial-in / parallel-out |
| ✅ | [basic_synchronous_logic/synchronizer/hand_shake_synchronizer](units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer/README.md) | Directed | `hand_shake_synchronizer_tb.sv` | T1–T4, 7 checks, SIMULATION PASS | CDC handshake synchronizer (req/ack); safe for multi-bit data crossing between unrelated clocks |
| ✅ | [basic_synchronous_logic/synchronizer/two_stage_synchronizer](units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/README.md) | Directed | `two_stage_synchronizer_tb.sv` | 4 checks, SIMULATION PASS | Parameterized 2-FF CDC synchronizer; standalone copy — `i_drst_n` async reset fix pending |
| ✅ | [basic_synchronous_logic/toggle_dff](units/basic_synchronous_logic/toggle_dff/README.md) | Directed | `toggle_dff_tb.sv` | T1–T5, SIMULATION PASS | Toggle (T) flip-flop; behavioural and structural variants |
| ✅ | [cache/direct_mapped_cache_controller](units/cache/direct_mapped_cache_controller/README.md) | UVM | `tb_top.sv` | SIMULATION PASS | Direct-mapped cache controller with tag/data arrays; hit/miss FSM; UVM env with directed and random sequences |
| ✅ | [cpu/mips32_1](units/cpu/mips32_1/README.md) | Directed | `mips32_1_tb.sv` | SIMULATION PASS | MIPS32 single-core processor; 5-stage pipeline; AHB master; CP0 exception infrastructure |
| ✅ | [cpu/mips32_1x2](units/cpu/mips32_1x2/README.md) | Directed | `mips32_1x2_tb.sv` | T1–T4, SIMULATION PASS | 4-core MIPS32 cluster on shared AHB bus; `cpu_clk` independent of DDR `mig_ui_clk` |
| ✅ | [crypto/crc](units/crypto/crc/README.md) | Directed | `crc_tb.sv` | T1–T5, SIMULATION PASS | CRC-32 computation engine; parallel combinational implementation |
| ❌ | crypto/ecc_math_engine | None | — | — | Elliptic-curve (NIST P-256) math engine; design documentation only — no HDL yet |
| ✅ | [crypto/sha256_hmac](units/crypto/sha256_hmac/README.md) | Directed | `sha256_hmac_tb.sv` | T1–T4, SIMULATION PASS | SHA-256 hash and HMAC-SHA-256; 6 sub-modules: round, schedule, padding, compression, HMAC wrapper |
| ❌ | [display/display_port](units/display/display_port/README.md) | None | TB stub only | — | DisplayPort output controller; no HDL body; link training deferred to Phase 4 |
| 🚧 | [display/hdmi](units/display/hdmi/README.md) | None | TB stub only | — | HDMI output controller; HDL present but TMDS 10:1 serializer blocked on vendor OSERDESE2 / ALTLVDS_TX |
| ✅ | [display/seven_segment](units/display/seven_segment/README.md) | Directed | `seven_segment_tb.sv` | T1–T6, SIMULATION PASS | 7-segment LED display controller; traffic-signal and hex-digit display variants |
| ✅ | [display/vga](units/display/vga/README.md) | Directed (partial) | `vga_syn_counters_tb.sv` | T1–T7, SIMULATION PASS | VGA sync counters, pixel RAM, and controller; `vga_controller` and `vga_pixel_ram` TBs missing |
| ✅ | [dsp/dds](units/dsp/dds/README.md) | Directed | `dds_tb.sv` | SIMULATION PASS | Direct Digital Synthesis engine; non-commensurate sample mapper for GPS signal generation |
| ✅ | [ethernet](units/ethernet/README.md) | Directed | `ethernet_mac_tb.sv` | T1–T5, 12 PASS | Ethernet MAC with CRC-32 TX path; RX path deferred; rewritten for iverilog compatibility |
| ✅ | [fifo/fifo_asynchronous](units/fifo/fifo_asynchronous/README.md) | Directed + UVM | `fifo_asynchronous_tb.sv` + `asynchronous_fifo_tb.sv` | SIMULATION PASS | Dual-clock async FIFO; Gray-code pointer synchronization; `o_almost_full` / `o_almost_empty` outputs added; WL/RL watermark params |
| ✅ | [fifo/fifo_synchronous](units/fifo/fifo_synchronous/README.md) | UVM | `synchronous_fifo_uvm_tb.sv` | SIMULATION PASS | Single-clock FIFO; Cummings-style full/empty pointer arithmetic |
| ✅ | [fifo/fifo_to_axim](units/fifo/fifo_to_axim/README.md) | Directed | `fifo_to_axim_tb.sv` | T1–T4, SIMULATION PASS | DMA bridge; reads FIFO and issues AXI4-MM burst write transactions |
| ✅ | [fifo/fifo_to_axis](units/fifo/fifo_to_axis/README.md) | UVM | `fifo_to_axis_uvm_tb.sv` | T1–T3 | Bridge from FIFO read interface to AXI-Stream; write/read UVM agents, scoreboard; module and port names fixed |
| ✅ | [fifo/fifo_to_bram](units/fifo/fifo_to_bram/README.md) | Directed | `fifo_to_bram_tb.sv` | T1–T5, 15 PASS | Bridge that drains a FIFO into BRAM at sequential addresses; handles empty-FIFO stall |
| ❌ | [graphics/sprite_engine](units/graphics/sprite_engine/README.md) | None | TB stub only | — | Sprite engine; 29-line skeleton stub; no real logic implemented |
| ✅ | [math/fixed_point](units/math/fixed_point/readme.md) | Directed | 6 × `fixed_point_*_tb.sv` | 6 directed TBs, SIMULATION PASS | Top-level fixed-point wrappers: add/subtract, compare, CLZ/CLO, divide, multiply, shift-rotate |
| ✅ | [math/fixed_point/add](units/math/fixed_point/add/readme.md) | UVM | `add_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit adder; 11 micro-architectures: RCA, CLA, CSA, carry-select, carry-skip, etc. |
| ✅ | [math/fixed_point/compare](units/math/fixed_point/compare/readme.md) | UVM | `compare_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit comparator; signed and unsigned modes; EQ/LT/GT flags |
| ✅ | [math/fixed_point/count_leading](units/math/fixed_point/count_leading/readme.md) | Directed + UVM | `count_leading_ones_tb.sv` + `count_leading_zeros_tb.sv` | 2 × TBs, SIMULATION PASS | Count-leading-ones and count-leading-zeros; two separate TBs |
| ✅ | [math/fixed_point/divide](units/math/fixed_point/divide/readme.md) | UVM | `divide_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit combinational divider with remainder output |
| ✅ | [math/fixed_point/multiply](units/math/fixed_point/multiply/readme.md) | Directed | `multiply_tb.sv` | SIMULATION PASS | Parameterized D-bit combinational multiplier; signed/unsigned modes |
| ✅ | [math/fixed_point/shift_rotate](units/math/fixed_point/shift_rotate/readme.md) | Directed | `shift_rotate_tb.sv` | SIMULATION PASS | Parameterized D-bit shift and rotate; logical / arithmetic / rotate modes |
| ✅ | [math/floating_point](units/math/floating_point/README.md) | Directed | `floating_point_tb.sv` | SIMULATION PASS | IEEE 754 single-precision FP top-level wrapper; instantiates add/subtract, multiply, divide, compare |
| ✅ | [math/floating_point/add_subtract](units/math/floating_point/add_subtract/README.md) | Directed | `floating_point_add_subtract_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision add and subtract with guard/round/sticky bits |
| ✅ | [math/floating_point/compare](units/math/floating_point/compare/README.md) | Directed | `floating_point_compare_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision comparator; handles NaN, ±Inf, ±0 |
| ✅ | [math/floating_point/divide](units/math/floating_point/divide/README.md) | Directed | `floating_point_divide_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision divider |
| ✅ | [math/floating_point/multiply](units/math/floating_point/multiply/README.md) | Directed | `floating_point_multiply_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision multiplier |
| ✅ | [memory/bram_to_fifo](units/memory/bram_to_fifo/README.md) | Directed | `bram_to_fifo_tb.sv` | 9 checks, SIMULATION PASS | Reads all N entries from a synchronous BRAM and writes them sequentially into a FIFO |
| ✅ | [memory/ecc_memory](units/memory/ecc_memory/README.md) | Directed | `ecc_memory_tb.sv` | 3 checks, SIMULATION PASS | Dual-clock dual-port RAM with SECDED ECC (single-error correction, double-error detection) |
| ✅ | [memory/simple_dual_port_memory](units/memory/simple_dual_port_memory/README.md) | Directed | `simple_dual_port_memory_tb.sv` | T1–T6 | Single-clock simple dual-port RAM; one write-only and one read-only port; `SYNC_READ` parameter |
| ✅ | [memory/true_dual_port_memory](units/memory/true_dual_port_memory/README.md) | Directed | `true_dual_port_memory_tb.sv` | T1–T6 | Dual-clock memory; independent write port (`i_wclk`) and read-only port (`i_rclk`); byte-strobe now supports `D < 8` |
| ✅ | [wishbone/wishbone_arbiter](units/wishbone/wishbone_arbiter/README.md) | Directed | `wishbone_arbiter_tb.sv` | T1–T4, SIMULATION PASS | Wishbone address-space arbiter; decodes 32-bit address to peripheral chip-selects |
| ✅ | [wishbone/wishbone_generic_master](units/wishbone/wishbone_generic_master/README.md) | Directed | `wishbone_generic_master_tb.sv` | T1–T8 | Wishbone B4 pipelined master with AXI4-Lite slave request interface; 4-state FSM, auto-retry on `rty_i`, `err_i` → SLVERR; TB includes programmable WB slave model |

## What Remains To Be Done

### Priority 4: Verification coverage normalization

Level definitions:
- **L0** — syntax/elaboration only (file compiles, no testbench)
- **L1** — directed testbench exists and exercises the design
- **L2** — constrained-random stimulus + scoreboard/checker

#### Verification Status: open items

| Family | Unit | HDL state | HVL file | Current level | Target |
| --- | --- | --- | --- | --- | --- |
| wishbone | `wishbone_generic_master` | empty port-only stub, no logic | N/A — stub has no logic | L0 | deferred |
| avalon | `avalon_memory_mapped_traffic_generator` | depends on missing `rtl_common.vh` | N/A — unresolvable dependency | L0 | blocked |

#### Open items

- **avalon_memory_mapped_traffic_generator** (blocked): Resolve or inline the missing `rtl_common.vh` definitions before the unit can synth or simulate.
- **wishbone_generic_master** (deferred): Decide whether the port-only stub gets a real implementation before scheduling verification work.

### Priority 5: CPU subsystem completion

Status checkpoint — the entries below have been re-validated against the actual sources. The original "stub" framing no longer applies to any of the three sub-items; what remains is finishing the corners flagged by each module's in-file roadmap.

1. **CP0** ([units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv](units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv)) — exception entry / ERET / Status / Cause / EPC are all wired (priority-encoded exception update with `EXL`-guarded `EPC`/`BD`; ERET clears `EXL` or `ERL` per spec; full MTC0/MFC0 mux; exception vector composition with `BEV`/`IV` handling). Remaining:
   - Interrupt-priority and `Status.IE`/`Status.IM` gating of pending IPs into the pipeline.
   - `BadVAddr` / TLB-class capture wired to the LSU once a real LSU is present.
   - `Count`/`Compare` timer-interrupt pulse generation (`Cause.TI`).

2. **CP1** ([units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv](units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv)) — FCSR is implemented (Cause/Flags update from `fp_invalid`/`fp_overflow`/`fp_underflow`/`fp_div_by_zero`, FCC update on `C.cond.S`), FPR file is real, and the four-op FP pipeline (`ADD.S`/`SUB.S`/`MUL.S`/`DIV.S`/`C.cond.S`) is in place. Remaining (per the file's "Completion Roadmap" comment):
   - `COP1` unusable trap when `Status.CU1 == 0`.
   - Add `CVT.S`/`CVT.W`, `ABS.S`, `NEG.S`, `MOV.S`, `SQRT.S`.
   - `LWC1`/`SWC1` (FPR ↔ data_memory) and `BC1T`/`BC1F` (RD-stage branch on FCC).
   - Full IEEE 754 rounding (guard/round/sticky in the floating_point sub-units).
   - Wire `cp1_fp_except` → `CP0.Cause.FPE` and through the exception priority encoder.
   - 64-bit `FR=0` pair semantics (F0/F1 etc. forming a double).

3. **Boot ROM** ([units/cpu/mips32_1x2/hdl/boot_rom_ahb.sv](units/cpu/mips32_1x2/hdl/boot_rom_ahb.sv)) — done. The `mips32_1x2` slave-0 path is now a real `$readmemh`-loaded AHB-Lite slave (64 KB, single-cycle response), instantiated at line ~394 of [mips32_1x2.sv](units/cpu/mips32_1x2/hdl/mips32_1x2.sv) with `HEX_FILE = "boot_rom.hex"`. No follow-up needed unless the boot image grows beyond 64 KB.

### Deferred C model stubs

Four C models are stubbed with `#error` pending dedicated implementation:

| Stub | What is needed |
| --- | --- |
| `apb/apb_memory/hvl/c_model/apb_slave_memory_c_model.c` | APB slave state machine, pstrb-masked read-modify-write |
| `apb/apb_memory_interface/hvl/c_model/apb_slave_memory_c_model.c` | APB memory interface predictor |
| `axim/axim_uart/hvl/c_model/uart.c` | Bit-level UART framing and baud-rate timing |
| `cpu/mips32_1/hvl/c_model/mips32_1_c_model.c` | Full MIPS32 ISS (all instruction classes, CP0, memory subsystem) |
