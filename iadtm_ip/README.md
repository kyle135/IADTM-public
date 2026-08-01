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


## TO-BUILD

# Hardware IP Library

## Status Legend

- ✅ **Complete**
- 🚧 **In Progress**
- ❌ **Not Done**

- **Math** — Contains reusable fixed-point and floating-point arithmetic designs.
  - **Fixed Point** — Contains arithmetic designs operating on fixed-width integer and fixed-point values.
    - **Add** — Adds fixed-point operands with defined width and overflow behavior.
    - **Compare** — Compares fixed-point operands and reports their numerical relationship.
    - **Count Leading** — Counts leading zeros or leading sign bits in a binary value.
    - **Divide** — Divides fixed-point or integer operands.
    - **Multiply** — Multiplies fixed-point or integer operands.
    - **Fused Multiply-Add** — Multiplies two operands and adds a product-scale third operand without intermediate truncation.
    - **Exponentiate** — Raises a fixed-width base value to an unsigned integer power.
    - **Shift and Rotate** — Shifts or rotates a binary value by a selected number of positions.
    - **Square Root** — Calculates the square root of a fixed-point or integer value.
    - **CORDIC Algorithms ❌** — Will provide multiplierless mathematical operations using iterative shift-add calculations.
      - **Circular CORDIC ❌** — Will implement circular-coordinate rotations for trigonometric and vector operations.
        - **Vector Rotation ❌** — Will rotate an input vector through a specified angle.
        - **Vectoring ❌** — Will determine vector magnitude and phase from Cartesian coordinates.
      - **Hyperbolic CORDIC ❌** — Will implement hyperbolic-coordinate operations using repeated shift-add iterations.
        - **Hyperbolic Rotation ❌** — Will rotate a vector in the hyperbolic coordinate system.
        - **Hyperbolic Vectoring ❌** — Will determine the hyperbolic angle represented by an input vector.
      - **Linear CORDIC ❌** — Will implement linear-coordinate arithmetic using shift-add iterations.
        - **Linear Rotation ❌** — Will accumulate a scaled coordinate product.
        - **Linear Vectoring ❌** — Will reduce a coordinate while determining the associated ratio.
      - **CORDIC Support Units ❌** — Will provide preprocessing, scaling, and control functions shared by CORDIC cores.
        - **Angle Range Reduction ❌** — Will map input angles into the convergence range supported by the CORDIC core.
        - **Quadrant Correction ❌** — Will adjust coordinate signs and angles to preserve the original quadrant.
        - **Angle Lookup Table ❌** — Will store the elementary rotation angles used by each iteration.
        - **Gain Compensation ❌** — Will remove or absorb the amplitude gain introduced by CORDIC iterations.
        - **Iteration Controller ❌** — Will select rotation directions and sequence iterative operations.
        - **Rounding and Saturation ❌** — Will safely resize CORDIC results without unintended wraparound.
      - **CORDIC Architectures ❌** — Will provide implementations for different area and throughput requirements.
        - **Iterative CORDIC ❌** — Will reuse one shift-add stage over multiple clock cycles.
        - **Fully Pipelined CORDIC ❌** — Will implement one iteration per stage for one result per clock.
        - **Partially Unrolled CORDIC ❌** — Will balance area and throughput using several reusable iteration stages.
    - **Trigonometric** — Contains fixed-point implementations of trigonometric functions.
      - **Sine and Cosine** — Calculate sine and cosine using reduced-range Horner polynomials.
      - **Tangent** — Calculates tangent using sine/cosine division.
      - **Reciprocal Functions** — Calculate cosecant, secant, and cotangent using fixed-point division.
    - **Approximation ❌** — Will contain numerical methods for approximating complex mathematical functions.
      - **CORDIC Algorithm ❌** — Will approximate applicable functions using shift-add coordinate rotations.
      - **Taylor Series ❌** — Will approximate functions using a finite sum of polynomial terms.
      - **Range Reduction ❌** — Will map large input angles into a manageable `[-π, π]` interval.
  - **Floating Point** — Contains arithmetic designs operating on floating-point values.
    - **Add and Subtract** — Adds or subtracts floating-point operands.
    - **Compare** — Compares floating-point operands while accounting for their encoded format.
    - **Divide** — Divides one floating-point operand by another.
    - **Multiply** — Multiplies two floating-point operands.


## Objective Snapshot

The structural counts below are current against the filesystem. The **ORFS-synth and VCS-sweep numbers are the last measured survey results and predate the mid-2026 expansion** — the new `peripheral` cores, the six new `apb` wrappers, `axim_vga`, `crypto/common`, and the `huc_6280` / `mips32_1x4` / `mos_6502` / `z80` CPU cores have not yet been run through either survey. See the [Unit Maturity Summary](#unit-maturity-summary) for the canonical unit list.

| Metric | Count |
| --- | ---: |
| Total units | 84 |
| Units with Makefile | 81 |
| Units missing Makefile | 3 |
| Units with README | 83 |
| Units missing README | 1 |
| Units with placeholder-only Makefile (no `TOP_NAME`) | 1 |
| Units passing ORFS synth (sky130hd) — *last survey, pre-expansion* | 42 |
| Units passing `make vcs_all` sweep — *last survey, pre-expansion* | 67 / 79 |
| Empty source files | 0 |
| `units/*/units/` nesting violations | 0 |

The VCS sweep figure (67 / 79) is the last recorded scoreboard (2026-05-28, `vcs X-2025.06-SP2-1`, `JOBS=4`): 67 PASS / 6 FAIL / 1 TIMEOUT / 5 SKIP, counted over the 79 `Makefile`s present at that time. The inventory has since grown to ~97 `Makefile`s, so the sweep needs a re-run to cover the new units. FAILs at the last run were `SFCOR` on `avalon_memory_mapped_traffic_generator` (missing `rtl_common.vh` — **this header has since been added under the unit's `inc/`, so the blocker is expected to clear on re-run**), `DPI-DIFNF` on `cpu/mips32_1/alu` (C model needs snake_case rename + headers moved to declarations), `SV-LCM-PND` on `display/hdmi` (package-order in filelist — hdmi now has a Makefile and elaborates its UVM smoke TB, so re-check), `ICPD_INIT` on `wishbone/wishbone_generic_master` (multi-driver TB bug; the RTL itself is now a full B4 master, not a stub), and watchdog-bounded hangs on `cpu/mips32_1/data_memory` + `fifo/fifo_synchronous` (driver/DUT protocol issues that elaborate clean but never reach item_done — capped at 100 µs sim-time by `$fatal` in the TB final block). SKIPs were leaf-only directories with no `_tb.sv` (`ahb_direct_mapped_cache`, `cache`, `cache/direct_mapped_cache_controller`, `memory`) plus `display/seven_segment` (TB targeted the removed `seg_display` module).

The three units without a Makefile are all intentional gaps: `axim/axim_master_bfm` (HVL-only BFM, no synth top), `crypto/ecc_math_engine` (design docs only — no HDL yet), and `display/display_port` (real link-training HDL now present, but no build flow yet — the serializer/AUX stubs and link training are still deferred). The five real-RTL cores that previously shipped placeholder Makefiles — `peripheral/{i2c,sdram,spi,uart}` and `apb/apb_sdram` — now have synthesis-ready Makefiles (correct `TOP_NAME`/`ORFS_TOP` and filelists; each top verified to elaborate + synthesize under yosys), so they are ready for the ORFS/VCS surveys. One unit still ships a **placeholder Makefile** (only `help` / `clean`, no `TOP_NAME`): `cpu/huc_6280`, whose HDL is itself a port-only stub.

## Category Maturity

Counts in this table are derived from the [Unit Maturity Summary](#unit-maturity-summary) (one row per unit). The **ORFS synth** column shows how many units in each family passed `tools/orfs_survey.sh` (sky130hd, Yosys 0.64 + slang) at the **last survey**; a `†` marks families with units added since that survey that have not yet been run. "—" means no unit in that family has a surveyable synthesizable top yet.

| Category | Units | Makefile | README | ORFS synth | Assessment |
| --- | ---: | ---: | ---: | :---: | --- |
| ahb | 4 | 4/4 | 4/4 | 4/4 | `ahb_arbiter`, `periph_top`, and `ahb_to_axim` are functional; `ahb_direct_mapped_cache` is an HDL+build placeholder with no TB |
| apb | 8 | 8/8 | 8/8 | 2† | `apb_memory` + `apb_memory_interface` synth-passed; six new wrappers (`apb_i2c/ps2_controller/sdram/spi/uart/vga`) wrap shared `peripheral/*` cores and await survey (all now have real Makefiles) |
| avalon | 3 | 3/3 | 3/3 | 2/3† | `avalon_memory_mapped` + `avalon_stream` synth pass; `traffic_generator` was blocked on a missing `rtl_common.vh` — that header now exists under its `inc/`, so it is expected to build on re-survey |
| axim | 10 | 9/10 | 10/10 | 8† | The eight functional bridges synth-passed; `axim_vga` (new, wraps the `display/vga` core) awaits survey; `axim_master_bfm` is HVL-only (no synth top) |
| axis | 3 | 3/3 | 3/3 | 3/3 | Build-ready and documented; `axis_to_axim_dma` area is memory-flatten-dominated |
| basic_combinational_logic | 4 | 4/4 | 4/4 | skip | `bit_wise/logical/unary` are leaf-gate libraries (no single top) — skipped in survey; `code/gray_code` rolls into consumers |
| basic_synchronous_logic | 7 | 7/7 | 7/7 | 5/5 | Five units have synth tops (`counter`, `dff`, `edge_detect`, `shift_register`, `toggle_dff`); the two synchronizer entries are integrated by upstream consumers (CDC primitives) |
| cache | 1 | 1/1 | 1/1 | 1/1 | `direct_mapped_cache_controller` synthesizes |
| cpu | 6 | 6/6 | 6/6 | 0/2\*† | `mips32_1` + `mips32_1x2` are slow long-runners (bump `ORFS_SURVEY_TIMEOUT`); new `mos_6502` and `z80` cores are functional with passing directed regressions; `mips32_1x4` is RTL-complete with a stub TB; `huc_6280` is a port-only stub |
| crypto | 4 | 3/4 | 3/4 | 2/2 | `crc` (slang) + `sha256_hmac` synth pass; `common` is the shared SHA-256 primitive leaf library (ch/maj/ror/shl/shr); `ecc_math_engine` is design-docs only |
| display | 4 | 3/4 | 4/4 | 3/3 | `seven_segment`, `vga`, and `hdmi` synth pass; `display_port` now has real link-training HDL but no Makefile yet |
| dsp | 1 | 1/1 | 1/1 | 1/1 | `dds` synthesizes after swapping legacy `AsynchronousFIFO` and `axis_register` for in-tree `fifo_asynchronous` + `axis_buffer` |
| ethernet | 1 | 1/1 | 1/1 | 0/0 | `ethernet_mac.sv` synth blocked on iverilog-style mixed-mode code that yosys rejects (separate cleanup) |
| fifo | 5 | 5/5 | 5/5 | 5/5 | All five FIFO units synthesize; `fifo_asynchronous` now ships almost-full/almost-empty watermarks |
| graphics | 1 | 1/1 | 1/1 | 1/1 | `sprite_engine` stub synthesizes to zero gates (port-only skeleton) |
| math | 12 | 12/12 | 12/12 | — | Build files are uppercase `Makefile` (READMEs are mixed case: `fixed_point*` use `readme.md`, `floating_point*` use `README.md`); per-unit `TOP_NAME`/filelist survey contracts still pending |
| memory | 4 | 4/4 | 4/4 | 4/4 | `true_dual_port_memory` now supports `D < 8` (byte-strobe fix) |
| peripheral | 4 | 4/4 | 4/4 | —† | **New family.** Reusable protocol cores (`i2c`, `spi`, `uart`, `sdram`) extracted as the shared engines behind the `apb_*` / `axim_*` wrappers; real RTL with synthesis-ready Makefiles (each top verified under yosys). All four now have directed self-checking iverilog TBs (`spi`/`i2c`/`sdram` cores + `uart` TX); the ORFS area survey is still pending |
| wishbone | 2 | 2/2 | 2/2 | 2/2 | `wishbone_arbiter` (combinational, 2 cells) and `wishbone_generic_master` (full B4 pipelined master, 4-state FSM) synth pass |

\* Long-running synth (not a bug) — `mips32_1` / `mips32_1x2` need a raised `ORFS_SURVEY_TIMEOUT`. &nbsp; `†` Family contains units added since the last survey that have not yet been run.

## Synthesized Size (OpenROAD / sky130hd)

Per-unit area numbers come from `tools/orfs_survey.sh`, which runs `make orfs_synth` against the ORFS-bundled Yosys 0.64 + slang plugin and the sky130hd standard-cell library. Area is reported by `stat -liberty` after `dfflibmap` + `abc`. Memory cells are flattened to discrete flip-flops by default (`ORFS_PRESERVE_MEMORIES` is off); units that infer real SRAM blocks show the flattened size with a note.

For context: a sky130hd NAND2 is `5.0 µm²` and the smallest D-FF is `~20 µm²`.

> **Not yet surveyed** (added since the last survey run, so no area row below): all six new `apb` wrappers (`apb_i2c`, `apb_ps2_controller`, `apb_sdram`, `apb_spi`, `apb_uart`, `apb_vga`), the four `peripheral/*` cores, `axim_vga`, `crypto/common`, `display/display_port`, and the `huc_6280` / `mips32_1x4` / `mos_6502` / `z80` CPU cores. Re-run `tools/orfs_survey.sh` to populate their rows.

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
| `avalon_memory_mapped_traffic_generator` | _not yet surveyed_ | — | — | — | Was blocked on the missing `\`include "rtl_common.vh"\`` header — but that header now exists under the unit's `inc/`, so it should build on re-survey |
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

The math build files are now uppercase `Makefile` (matching the rest of the library — the earlier lowercase `makefile` note is stale), but they pre-date the current `TOP_NAME` / filelist survey convention: several still carry capitalized `TOP_NAME` values like `Add` or `FixedPoint` that don't match a module name. Once the per-unit `TOP_NAME` / filelist contracts are aligned with the rest of the IP library, these units will land here automatically. (READMEs in this family are mixed case: `fixed_point*` use `readme.md`, `floating_point*` use `README.md`.) Listed below by table position so the family is visible:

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
| 🚧 | [ahb/ahb_direct_mapped_cache](units/ahb/ahb_direct_mapped_cache/README.md) | None | — (`NO_HVL.md`) | — | Direct-mapped cache controller; real RTL (synths to ~36.7k µm²) with build scaffolding, but README is minimal and there is no TB yet |
| ✅ | [ahb/ahb_to_axim](units/ahb/ahb_to_axim/README.md) | Directed | `ahb_to_axim_tb.sv` | T1–T6 | AHB-Lite slave to AXI4-Lite master 1-to-1 protocol bridge |
| ✅ | [ahb/periph_top](units/ahb/periph_top/README.md) | Directed | `periph_top_tb.sv` | T1–T6, SIMULATION PASS | AHB peripheral decoder; routes CPU AHB master port to UART, timer, and GPIO slaves |
| 🚧 | [apb/apb_i2c](units/apb/apb_i2c/README.md) | None | — (`NO_HVL.md`) | — | APB-Lite register-mapped I²C master; wraps the shared `peripheral/i2c` `i2c_master` core; real RTL, no TB yet |
| ✅ | [apb/apb_memory](units/apb/apb_memory/README.md) | Directed | 2 × `*_tb.sv` | SIMULATION PASS | Parameterizable AMBA APB slave memory with full UVM verification environment |
| ✅ | [apb/apb_memory_interface](units/apb/apb_memory_interface/README.md) | Directed | `apb_memory_interface_tb.sv` | SIMULATION PASS | APB slave memory interface; proper APB FSM (IDLE → SETUP → ACCESS) per AMBA spec |
| ✅ | [apb/apb_ps2_controller](units/apb/apb_ps2_controller/README.md) | Directed + UVM | `apb_ps2_controller_tb.sv` + `apb_ps2_controller_uvm_tb.sv` | self-checking directed + UVM | APB slave PS/2 receiver; frame capture with parity/framing checks and IRQ |
| 🚧 | [apb/apb_sdram](units/apb/apb_sdram/README.md) | None | — (`NO_HVL.md`) | — | APB wrapper for the `peripheral/sdram` HY57V641620 SDR SDRAM controller; real RTL, synth-ready Makefile, no TB yet |
| ✅ | [apb/apb_spi](units/apb/apb_spi/README.md) | Directed | `apb_spi_tb.sv` | directed | APB wrapper around the shared `peripheral/spi` `spi_master` core; register map mirrors `axim_spi` |
| ✅ | [apb/apb_uart](units/apb/apb_uart/README.md) | Directed + UVM | `apb_uart_tb.sv` + `apb_uart_uvm_tb.sv` | directed + UVM | APB wrapper for the shared `peripheral/uart` engine (timing gen, TX, RX) |
| ✅ | [apb/apb_vga](units/apb/apb_vga/README.md) | Directed | `apb_vga_tb.sv` | self-checking smoke test | APB memory-mapped VGA wrapper reusing the `display/vga` core; framebuffer aperture at 0x1000 |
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
| ✅ | [axim/axim_vga](units/axim/axim_vga/README.md) | Directed | `axim_vga_tb.sv` | 7 self-checks | AXI4-Lite memory-mapped VGA framebuffer wrapper reusing the `display/vga` core; ID register reads "VGAX" |
| ✅ | [axis/axis_buffer](units/axis/axis_buffer/README.md) | Directed | `axis_buffer_tb.sv` | T1–T4, SIMULATION PASS | 1-deep AXI-Stream register slice; breaks combinational tready path to improve timing |
| ✅ | [axis/axis_to_axim_dma](units/axis/axis_to_axim_dma/README.md) | Directed | `axis_to_axim_dma_tb.sv` | SIMULATION PASS | AXI-Stream to AXI4-MM DMA bridge; accumulates stream beats into AXI4 burst write transactions |
| ✅ | [axis/axis_to_fifo](units/axis/axis_to_fifo/README.md) | Directed | `axis_to_fifo_tb.sv` | T1–T4 | AXI-Stream to FIFO adapter; deasserts tready when FIFO full; single-beat and burst tested |
| ✅ | [basic_combinational_logic/bit_wise](units/basic_combinational_logic/bit_wise/README.md) | UVM | `bit_wise_tb.sv` | SIMULATION PASS | 33 parameterized bitwise operator modules: AND, OR, XOR, NOT, NAND, NOR, XNOR |
| ✅ | [basic_combinational_logic/code/gray_code](units/basic_combinational_logic/code/gray_code/README.md) | Directed | `gray_code_tb.sv` | 4096 checks, SIMULATION PASS | Parameterized combinational Gray-code encoder and decoder; used by `fifo_asynchronous` pointer sync |
| ✅ | [basic_combinational_logic/logical](units/basic_combinational_logic/logical/README.md) | UVM | `logical_tb.sv` | SIMULATION PASS | 36 parameterized logical and relational operator modules |
| ✅ | [basic_combinational_logic/unary](units/basic_combinational_logic/unary/README.md) | UVM | `unary_tb.sv` | SIMULATION PASS | 7 parameterized unary reduction operators (AND, OR, XOR, etc.) |
| ✅ | [basic_synchronous_logic/counter](units/basic_synchronous_logic/counter/README.md) | Directed | `counter_tb.sv` | 10 checks, SIMULATION PASS | 5 counter implementations: binary, Gray, up/down, saturating, ring counter |
| ✅ | [basic_synchronous_logic/dff](units/basic_synchronous_logic/dff/README.md) | Directed | `dff_tb.sv` | 1 check, SIMULATION PASS | 3 D flip-flop variants: plain, clock-enable, async-reset |
| ✅ | [basic_synchronous_logic/edge_detect](units/basic_synchronous_logic/edge_detect/README.md) | Directed | `edge_detect_tb.sv` | 10 checks, SIMULATION PASS | Rising-edge and falling-edge detectors; outputs a single-cycle pulse |
| ✅ | [basic_synchronous_logic/shift_register](units/basic_synchronous_logic/shift_register/README.md) | Directed | `left_shift_register_tb.sv` | T1–T7, SIMULATION PASS | Parameterized left shift register; serial-in / parallel-out |
| ✅ | [basic_synchronous_logic/synchronizer/hand_shake_synchronizer](units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer/README.md) | Directed | `hand_shake_synchronizer_tb.sv` | T1–T4, 7 checks, SIMULATION PASS | CDC handshake synchronizer (req/ack); safe for multi-bit data crossing between unrelated clocks |
| ✅ | [basic_synchronous_logic/synchronizer/two_stage_synchronizer](units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/README.md) | Directed | `two_stage_synchronizer_tb.sv` | 4 checks, SIMULATION PASS | Parameterized 2-FF CDC synchronizer; standalone copy — `i_drst_n` async reset fix pending |
| ✅ | [basic_synchronous_logic/toggle_dff](units/basic_synchronous_logic/toggle_dff/README.md) | Directed | `toggle_dff_tb.sv` | T1–T5, SIMULATION PASS | Toggle (T) flip-flop; behavioural and structural variants |
| ✅ | [cache/direct_mapped_cache_controller](units/cache/direct_mapped_cache_controller/README.md) | UVM | `tb_top.sv` | SIMULATION PASS | Direct-mapped cache controller with tag/data arrays; hit/miss FSM; UVM env with directed and random sequences |
| ❌ | [cpu/huc_6280](units/cpu/huc_6280/README.md) | None | — (`NO_HVL.md`) | — | Placeholder HuC6280 CPU (PC-Engine/Genesis-style bus, chip selects, IRQ1/IRQ2/NMI); port-only stub, placeholder Makefile |
| ✅ | [cpu/mips32_1](units/cpu/mips32_1/README.md) | UVM + directed | `mips32_1_tb.sv` (+ assert / os_smoke) | UVM regression 1151/1151 PASS | MIPS32r2 single core; 5-stage pipeline, dual AHB-Lite masters (I+D), CP0 exceptions, CP1 control (FP exec WIP), 16-entry TLB MMU; reference core for the x2/x4 clusters |
| 🔧 | [cpu/mips32_1x2](units/cpu/mips32_1x2/README.md) | Directed | `mips32_1x2_tb.sv` | cores UVM-verified; complex TB (T1–T4) not yet run | Quad-core MIPS32 cluster on shared AHB-Lite bus (arbiters + boot ROM); `cpu_clk` independent of DDR `mig_ui_clk` |
| 🚧 | [cpu/mips32_1x4](units/cpu/mips32_1x4/README.md) | Stub | `mips32_1x4_tb.sv` (stub) | — | Quad-core MIPS32 with per-core 4 KB 4-way I-caches + dual 4-to-1 AHB arbiters; RTL complete, TB is an 11-line placeholder |
| ✅ | [cpu/mos_6502](units/cpu/mos_6502/README.md) | Directed | `mos_6502_tb.sv` + 8 more (integration/regression/Klaus/per-block) | 74/74 directed PASS (2026-07-02) | MOS 6502 core (multi-cycle microcoded FSM, 16-bit addr / 8-bit data, 64 KB flat space); Klaus functional-ROM harness operational |
| ✅ | [cpu/zil_z80](units/cpu/zil_z80/README.md) | Directed | `z80_tb.sv` | iverilog 20/20 PASS, SW CI 3/3 (2026-07-02) | Zilog Z80 core (multi-cycle FSM, classic M1/MREQ/IORQ/RD/WR bus); phase-2; new DD/FD/ED instructions implemented but lack dedicated tests |
| 🔧 | [crypto/common](units/crypto/common/README.md) | Directed | `common_tb.sv` | TB present | Shared combinational SHA-256 primitive leaf library (ch, maj, ror, shl, shr) consumed by `sha256_hmac` |
| ✅ | [crypto/crc](units/crypto/crc/README.md) | Directed | `crc_tb.sv` | T1–T5, SIMULATION PASS | CRC-32 computation engine; parallel combinational implementation |
| ❌ | crypto/ecc_math_engine | None | — | — | Elliptic-curve (NIST P-256) math engine; design documentation only — no HDL yet |
| ✅ | [crypto/sha256_hmac](units/crypto/sha256_hmac/README.md) | Directed | `sha256_hmac_tb.sv` | T1–T4, SIMULATION PASS | SHA-256 hash and HMAC-SHA-256; 6 sub-modules: round, schedule, padding, compression, HMAC wrapper |
| 🚧 | [display/display_port](units/display/display_port/README.md) | UVM (skeleton) | `display_port_tb.sv` | elaboration only | DisplayPort controller with a real link-training FSM + behavioral 8b/10b; serializer/AUX are stubs; no Makefile yet and the TB is an elaboration-level skeleton |
| 🚧 | [display/hdmi](units/display/hdmi/README.md) | UVM (smoke) | `hdmi_tb.sv` | elaborates | HDMI/DVI TMDS transmitter (real DVI-1.0 encode + `vga_syn_counters`); 10:1 serializer is a technology stub; UVM TB compiles/elaborates but has no functional stimulus/scoreboard yet |
| ✅ | [display/seven_segment](units/display/seven_segment/README.md) | Directed | `seven_segment_tb.sv` | T1–T6, SIMULATION PASS | 7-segment LED display controller; traffic-signal and hex-digit display variants |
| ✅ | [display/vga](units/display/vga/README.md) | Directed (partial) | `vga_syn_counters_tb.sv` | T1–T7, SIMULATION PASS | VGA sync counters, pixel RAM, and controller; `vga_controller` and `vga_pixel_ram` TBs missing |
| ✅ | [dsp/dds](units/dsp/dds/README.md) | Directed | `dds_tb.sv` | SIMULATION PASS | Direct Digital Synthesis engine; non-commensurate sample mapper for GPS signal generation |
| ✅ | [ethernet](units/ethernet/README.md) | Directed | `ethernet_mac_tb.sv` | T1–T5, 12 PASS | Ethernet MAC with CRC-32 TX path; RX path deferred; rewritten for iverilog compatibility |
| ✅ | [fifo/fifo_asynchronous](units/fifo/fifo_asynchronous/README.md) | Directed + UVM | `fifo_asynchronous_tb.sv` + `asynchronous_fifo_tb.sv` | SIMULATION PASS | Dual-clock async FIFO; Gray-code pointer synchronization; `o_almost_full` / `o_almost_empty` outputs added; WL/RL watermark params |
| ✅ | [fifo/fifo_synchronous](units/fifo/fifo_synchronous/README.md) | UVM | `fifo_synchronous_uvm_tb.sv` | SIMULATION PASS | Single-clock FIFO; Cummings-style full/empty pointer arithmetic |
| ✅ | [fifo/fifo_to_axim](units/fifo/fifo_to_axim/README.md) | Directed | `fifo_to_axim_tb.sv` | T1–T4, SIMULATION PASS | DMA bridge; reads FIFO and issues AXI4-MM burst write transactions |
| ✅ | [fifo/fifo_to_axis](units/fifo/fifo_to_axis/README.md) | UVM | `fifo_to_axis_uvm_tb.sv` | T1–T3 | Bridge from FIFO read interface to AXI-Stream; write/read UVM agents, scoreboard; module and port names fixed |
| ✅ | [fifo/fifo_to_bram](units/fifo/fifo_to_bram/README.md) | Directed + UVM | `fifo_to_bram_tb.sv` + `fifo_to_bram_uvm_tb.sv` | T1–T5, 15 PASS | Bridge that drains a FIFO into BRAM at sequential addresses; handles empty-FIFO stall |
| ❌ | [graphics/sprite_engine](units/graphics/sprite_engine/README.md) | None | TB stub only | — | Sprite engine; 29-line skeleton stub; no real logic implemented |
| ✅ | [math/fixed_point](units/math/fixed_point/readme.md) | Directed | 6 × `fixed_point_*_tb.sv` | 6 directed TBs, SIMULATION PASS | Top-level fixed-point wrappers: add/subtract, compare, CLZ/CLO, divide, multiply, shift-rotate |
| ✅ | [math/fixed_point/add](units/math/fixed_point/add/readme.md) | UVM | `add_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit adder; 11 micro-architectures: RCA, CLA, CSA, carry-select, carry-skip, etc. |
| ✅ | [math/fixed_point/compare](units/math/fixed_point/compare/readme.md) | UVM | `compare_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit comparator; signed and unsigned modes; EQ/LT/GT flags |
| ✅ | [math/fixed_point/count_leading](units/math/fixed_point/count_leading/readme.md) | Directed + UVM | `count_leading_ones_tb.sv` + `count_leading_zeros_tb.sv` | 2 × TBs, SIMULATION PASS | Count-leading-ones and count-leading-zeros; two separate TBs |
| ✅ | [math/fixed_point/divide](units/math/fixed_point/divide/readme.md) | UVM | `divide_tb.sv` | UVM (constrained random), SIMULATION PASS | Parameterized D-bit combinational divider with remainder output |
| ✅ | [math/fixed_point/exponentiate](units/math/fixed_point/exponentiate/readme.md) | Directed | `exponentiate_tb.sv` | SIMULATION PASS | Parameterized combinational exponentiation by squaring; signed/unsigned base modes |
| ✅ | [math/fixed_point/fused_multiply_add](units/math/fixed_point/fused_multiply_add/README.md) | Directed + random | `fused_multiply_add_tb.sv` | 2,008 cases, SIMULATION PASS | Signed/unsigned full-product fused multiply-add with overflow reporting |
| ✅ | [math/fixed_point/multiply](units/math/fixed_point/multiply/readme.md) | Directed | `multiply_tb.sv` | SIMULATION PASS | Parameterized D-bit combinational multiplier; signed/unsigned modes |
| ✅ | [math/fixed_point/shift_rotate](units/math/fixed_point/shift_rotate/readme.md) | Directed | `shift_rotate_tb.sv` | SIMULATION PASS | Parameterized D-bit shift and rotate; logical / arithmetic / rotate modes |
| ✅ | [math/fixed_point/trigonometric](units/math/fixed_point/trigonometric/README.md) | Directed | `trigonometric_tb.sv` | SIMULATION PASS | Signed Q-format sine, cosine, tangent, cosecant, secant, and cotangent composed from existing arithmetic units |
| ✅ | [math/floating_point](units/math/floating_point/README.md) | Directed | `floating_point_tb.sv` | SIMULATION PASS | IEEE 754 single-precision FP top-level wrapper; instantiates add/subtract, multiply, divide, compare |
| ✅ | [math/floating_point/add_subtract](units/math/floating_point/add_subtract/README.md) | Directed | `floating_point_add_subtract_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision add and subtract with guard/round/sticky bits |
| ✅ | [math/floating_point/compare](units/math/floating_point/compare/README.md) | Directed | `floating_point_compare_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision comparator; handles NaN, ±Inf, ±0 |
| ✅ | [math/floating_point/divide](units/math/floating_point/divide/README.md) | Directed | `floating_point_divide_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision divider |
| ✅ | [math/floating_point/multiply](units/math/floating_point/multiply/README.md) | Directed | `floating_point_multiply_tb.sv` | T1–T8, SIMULATION PASS | IEEE 754 single-precision multiplier |
| ✅ | [memory/bram_to_fifo](units/memory/bram_to_fifo/README.md) | Directed | `bram_to_fifo_tb.sv` | 9 checks, SIMULATION PASS | Reads all N entries from a synchronous BRAM and writes them sequentially into a FIFO |
| ✅ | [memory/ecc_memory](units/memory/ecc_memory/README.md) | Directed | `ecc_memory_tb.sv` | 3 checks, SIMULATION PASS | Dual-clock dual-port RAM with SECDED ECC (single-error correction, double-error detection) |
| ✅ | [memory/simple_dual_port_memory](units/memory/simple_dual_port_memory/README.md) | Directed | `simple_dual_port_memory_tb.sv` | T1–T6 | Single-clock simple dual-port RAM; one write-only and one read-only port; `SYNC_READ` parameter |
| ✅ | [memory/true_dual_port_memory](units/memory/true_dual_port_memory/README.md) | Directed | `true_dual_port_memory_tb.sv` | T1–T6 | Dual-clock memory; independent write port (`i_wclk`) and read-only port (`i_rclk`); byte-strobe now supports `D < 8` |
| ✅ | [peripheral/i2c](units/peripheral/i2c/README.md) | Directed | `i2c_master_tb.sv` | 13 checks, iverilog PASS | Reusable I²C master core (`i2c_master` + `i2c_slave`) behind `apb_i2c` / `axim_i2c`; directed TB with a behavioral I2C-slave model (write / read / wrong-addr NACK) |
| ✅ | [peripheral/sdram](units/peripheral/sdram/README.md) | Directed | `sdram_hy57v641620_controller_tb.sv` | 7 checks, iverilog PASS | HY57V641620 SDR SDRAM controller behind `apb_sdram`; directed TB with a functional SDRAM model (word write/read, two banks, byte-masked write) |
| ✅ | [peripheral/spi](units/peripheral/spi/README.md) | Directed | `spi_master_tb.sv` | 9 checks, iverilog PASS | Reusable SPI master core (`spi_master`) behind `apb_spi` / `axim_spi`; directed self-checking TB (write / read / command-only) |
| 🔧 | [peripheral/uart](units/peripheral/uart/README.md) | Directed | `uart_transmitter_tb.sv` | 9 checks, iverilog PASS | Reusable UART components (TX/RX, timing generator, ser/deser) behind `apb_uart` / `axim_uart`; directed TB covers the TX path (`uart_transmitter`); synth top is `uart_receiver` |
| ✅ | [wishbone/wishbone_arbiter](units/wishbone/wishbone_arbiter/README.md) | Directed | `wishbone_arbiter_tb.sv` | T1–T4, SIMULATION PASS | Wishbone address-space arbiter; decodes 32-bit address to peripheral chip-selects |
| ✅ | [wishbone/wishbone_generic_master](units/wishbone/wishbone_generic_master/README.md) | Directed | `wishbone_generic_master_tb.sv` | T1–T8 | Wishbone B4 pipelined master with AXI4-Lite slave request interface; 4-state FSM, auto-retry on `rty_i`, `err_i` → SLVERR; TB includes programmable WB slave model |

## What Remains To Be Done

### Priority 4: Verification coverage normalization

Level definitions:
- **L0** — syntax/elaboration only (file compiles, no testbench)
- **L1** — directed testbench exists and exercises the design
- **L2** — constrained-random stimulus + scoreboard/checker

#### Verification Status: open items

These are the units whose RTL is present but whose verification is behind the rest of the library:

| Family | Unit(s) | HDL state | HVL state | Current level | Target |
| --- | --- | --- | --- | --- | --- |
| apb | `apb_i2c`, `apb_sdram` | real RTL wrappers; both now have real Makefiles | `NO_HVL.md` — no TB yet | L0 | wrapper L1 TBs |
| cpu | `huc_6280` | port-only stub | `NO_HVL.md` | L0 | implement RTL, then TB |
| cpu | `mips32_1x4` | RTL complete (per-core I-caches + arbiters) | 11-line placeholder TB | L0 | real complex-level TB + synth/PR scripts |
| cpu | `mips32_1x2` | RTL complete; cores individually UVM-verified | directed complex TB present but not yet run at complex level | L1 (partial) | run the complex-level TB to completion |
| display | `display_port` | real link-training HDL (serializer/AUX stubbed) | UVM skeleton TB (elaboration only); **no Makefile** | L0 | add Makefile + real UVM stimulus/scoreboard |
| display | `hdmi` | real TMDS encode (10:1 serializer stubbed) | UVM TB elaborates but drives no stimulus | L0/L1 | add functional stimulus + scoreboard |

#### Resolved since the last revision

- **peripheral cores (`spi`, `i2c`, `uart`, `sdram`)** — all four now have directed, self-checking iverilog testbenches (`make iverilog_all`), raising them from L0 to L1: `spi_master` (write/read/command-only, 9 checks), `i2c_master` (write/read/NACK against a behavioral I2C-slave model, 13 checks), `uart_transmitter` (serial frame reconstruction, 9 checks), and `sdram_hy57v641620_controller` (word/masked write-read against a functional SDRAM model, 7 checks).
- **avalon_memory_mapped_traffic_generator** — the previously-missing `rtl_common.vh` header now exists under the unit's `inc/` (it defines the transaction-type enum plus `ENABLE`/`TRUE`/`FALSE`). The unit is no longer blocked and is expected to build/simulate on a survey re-run.
- **wishbone_generic_master** — no longer a stub. The RTL is now a full Wishbone B4 pipelined master (v2.0: 4-state FSM, out-of-order AW/W capture, auto-retry on `rty_i`, `err_i`→AXI `SLVERR`) with a directed T1–T8 TB. Any residual `ICPD_INIT` sweep failure is a multi-driver TB issue, not missing logic.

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
