# IADTM IP Library: Current State, Gaps, and Brutal Truth

This document is not marketing copy. It is a direct technical status report of the IP library under this directory.

> **Coding Standards:** All RTL and HVL must conform to [`doc/CODING_STANDARDS.md`](doc/CODING_STANDARDS.md).
> Reference style: `units/axis/axis_to_axim_dma/hdl/axis_to_axim_dma.sv`.

## What This Repository Is

IADTM IP is a mixed-maturity RTL/HVL library organized by protocol and function families under [units](units), with shared tool infrastructure in [inc/tools.mk](inc/tools.mk) and per-unit build entrypoints where available.

Primary intent:

1. reusable Verilog/SystemVerilog IP cores
2. simulation-capable unit verification (where HVL exists)
3. FPGA and ASIC portability through per-unit Makefiles and shared simulator tooling

## Objective Snapshot (As-Is)

Measured from current tree structure:

1. Total directories under [units](units): 921
2. Total SV/SVH source artifacts under [units](units): 689
3. Units discovered by structural convention: 57
4. Units with Makefile: 28
5. Units missing Makefile: 29
6. Units with README: 37
7. Empty source files found (.sv/.svh/.c): 0 (was 18; all resolved — see Priority 2)

Bottom line:

- The repository has substantial volume.
- The repository does not have consistent production readiness.
- Buildability and documentation are uneven and, in multiple categories, objectively incomplete.

## What Is Working Well

1. CPU core [units/cpu/mips32_1](units/cpu/mips32_1) has recent active development and strong UVM traction (documented passing regressions).
2. Shared AHB arbiter unit now exists and includes full UVM scaffolding: [units/ahb/ahb_arbiter](units/ahb/ahb_arbiter).
3. Several mature-looking functional clusters exist (for example parts of fixed-point math and FIFO families) with Makefiles and local READMEs.
4. Tooling backbone in [inc/tools.mk](inc/tools.mk) is broad (Vivado/Questa/iVerilog/Verilator/Yosys hooks).

## Hard Findings (Specific and Brutal)

### 1) Repository conventions are not consistently enforced

Evidence:

1. 29 out of 57 discovered units have no Makefile.
2. 20 out of 57 discovered units have no README.
3. Several categories use inconsistent depth and naming patterns:
   - [units/avalon/units](units/avalon/units)
   - [units/crypto/units](units/crypto/units)
   - [units/wishbone/units](units/wishbone/units)
4. Mixed case naming exists in parallel forms (example: Counter vs Counters), increasing automation fragility.

Impact:

- top-level discovery scripts become brittle
- onboarding cost is high
- CI standardization is currently unrealistic without cleanup

### 2) UVM orchestration script is currently broken as a workflow tool

File: [run_uvm_units.sh](run_uvm_units.sh)

Verified blockers:

1. not executable (`chmod +x` not set)
2. CRLF line endings cause immediate shell parse failures
3. internal variable name mismatch (lowercase declarations vs uppercase usage) means runtime behavior is inconsistent even after line-ending correction

Impact:

- no reliable one-command regression orchestration across units
- current pass/fail status is mostly manual and per-unit

### 3) Empty source files remain in critical trees

Examples (not exhaustive):

1. [units/basic_synchronous_logic/Counter/hdl/binary_counter.sv](units/basic_synchronous_logic/Counter/hdl/binary_counter.sv)
2. [units/basic_synchronous_logic/DFF/hdl/DFF.sv](units/basic_synchronous_logic/DFF/hdl/DFF.sv)
3. [units/crypto/units/crc/hdl/crc.sv](units/crypto/units/crc/hdl/crc.sv)
4. [units/display/hdmi/hdl/hdmi.sv](units/display/hdmi/hdl/hdmi.sv)
5. [units/cpu/mips32_1/coprocessor_0/hvl/coprocessor_0_hvl_pkg.sv](units/cpu/mips32_1/coprocessor_0/hvl/coprocessor_0_hvl_pkg.sv)

Impact:

- false signal of completeness
- wasted debug time when empty modules compile into ambiguous failures
- weak confidence in category-level maturity

### 4) Category maturity is highly uneven

Per-category structural coverage summary:

| Category | Discovered Units | Makefile Coverage | README Coverage | HDL Coverage | HVL Coverage | Brutal Assessment |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| ahb | 2 | 1/2 | 1/2 | 2/2 | 2/2 | Improving quickly, still not fully normalized |
| apb | 3 | 3/3 | 2/3 | 3/3 | 3/3 | Structurally solid, some quality debt |
| axim | 10 | 5/10 | 1/10 | 8/10 | 7/10 | Wide footprint, weak standardization |
| axis | 3 | 3/3 | 0/3 | 3/3 | 3/3 | Build-ready but undocumented |
| basic_combinational_logic | 4 | 3/4 | 4/4 | 3/4 | 3/4 | Good docs, uneven top-level packaging |
| basic_synchronous_logic | 7 | 1/7 | 0/7 | 5/7 | 0/7 | High risk, incomplete library state |
| cpu | 3 | 1/3 | 2/3 | 2/3 | 1/3 | One mature core, one integration shell, one thin wrapper |
| display | 4 | 0/4 | 0/4 | 3/4 | 3/4 | Prototype state, not productized |
| dsp | 1 | 1/1 | 1/1 | 1/1 | 1/1 | Small but structured |
| ethernet | 1 | 0/1 | 0/1 | 0/1 | 1/1 | Verification shell without complete RTL footprint |
| fifo | 5 | 4/5 | 5/5 | 5/5 | 5/5 | One of the healthier families |
| graphics | 1 | 0/1 | 1/1 | 0/1 | 1/1 | Documentation-heavy, integration risk remains |
| math | 3 | 2/3 | 1/3 | 2/3 | 3/3 | Strong activity, inconsistent packaging |
| memory | 6 | 3/6 | 4/6 | 5/6 | 5/6 | Usable islands, not uniformly productionized |
| system_controller_unit | 3 | 1/3 | 0/3 | 3/3 | 0/3 | RTL present, verification/doc debt |
| wishbone | 1 | 0/1 | 0/1 | 0/1 | 1/1 | Structural mismatch and low readiness |

## What Remains To Be Done (Specific)

### Priority 0: Unblock engineering workflow (COMPLETED)

1. Fixed [run_uvm_units.sh](run_uvm_units.sh):
   - CRLF converted to LF — script is now shell-parseable
   - Variable naming was already consistent (lowercase throughout); no change needed
   - Simulator target sequence updated: removed Verilator and iVerilog entries;
     sequence is now `("questa_all")` targeting QuestaSim Pro from Libero SoC 2025.1
2. Updated [inc/tools.mk](inc/tools.mk):
   - Replaced stale `/NAS/tools/QuestaSim` Linux path
   - `QUESTA_HOME` now points to `C:\Microchip\Libero_SoC_2025.1\QuestaSim_Pro\win64`
   - `MODELSIM_HOME` added for `C:\Microchip\Libero_SoC_2025.1\ModelSim_Pro\win32acoem`
   - Verilator and iVerilog tool variables remain in `tools.mk` for reference but
     are not part of any default target sequence

**Simulator policy:** Only QuestaSim Pro or ModelSim Pro from Microchip Libero SoC 2025.1
are supported. Verilator, iVerilog, and Xsim (Vivado) are not used in this project.

### Priority 1: Standardize unit contract (COMPLETED)

Define and enforce mandatory minimum for every unit:

1. Makefile
2. README
3. hdl directory
4. inc directory
5. optional but explicit hvl status (present or intentionally absent)

Implemented:

1. Contract linter: [tools/check_unit_contract.sh](tools/check_unit_contract.sh)
2. Baseline exception lists: [tools/unit_contract_baseline](tools/unit_contract_baseline)
3. Explicit no-HVL declarations via `NO_HVL.md` for units intentionally lacking HVL
4. Make target: `make contract`
5. CI integration through [tools/check_sanity.sh](tools/check_sanity.sh) and workflow [../.github/workflows/iadtm_ip_sanity.yml](../.github/workflows/iadtm_ip_sanity.yml)

Enforcement model:

1. New regressions fail CI immediately (unexpected contract violations)
2. Fixed legacy debt is detected as stale allowlist entries and must be removed from baseline

### Priority 2: Eliminate deceptive placeholders (COMPLETED)

Audit result: of the 18 files originally listed in [tools/known_empty_sources.txt](tools/known_empty_sources.txt),
7 were already implemented (stale entries). The remaining 11 have been resolved:

| File | Resolution |
| --- | --- |
| `math/fixed_point/shift_rotate/hvl/c_model/shift_rotate.c` | Implemented — includes `shift_rotate.h` (logical, arithmetic, circular shift functions) |
| `cpu/mips32_1/alu/hvl/coverage_collector/src/alu_coverage_collector.svh` | Implemented — `uvm_subscriber` with covergroup for opcode, func code, flags, data patterns, cross |
| `cpu/mips32_1/coprocessor_0/hvl/coprocessor_0_hvl_pkg.sv` | Skeleton — UVM package with `cp0_seq_item` (MFC0/MTC0, valid addr constraint) |
| `display/hdmi/hvl/hdmi_hvl_pkg.sv` | Skeleton — UVM package with `hdmi_pixel_item` transaction type |
| `display/hdmi/hvl/hdmi_tb.sv` | Implemented — dual-top with 25 MHz pixel clock, 125 MHz 5x clock, DUT |
| `display/display_port/hvl/display_port_tb.sv` | Implemented — dual-top with 148.5 MHz clock, DUT at 1080p/60Hz |
| `ethernet/hvl/sequences/src/sequences_pkg.sv` | Implemented — `eth_unicast_seq` and `eth_broadcast_seq` using `transactions_pkg` |
| `apb/apb_memory/hvl/c_model/apb_slave_memory_c_model.c` | Explicit `#error` stub — fails at compile with descriptive message |
| `apb/apb_memory_interface/hvl/c_model/apb_slave_memory_c_model.c` | Explicit `#error` stub |
| `axim/axim_uart/hvl/c_model/uart.c` | Explicit `#error` stub |
| `cpu/mips32_1/hvl/c_model/mips32_1_c_model.c` | Explicit `#error` stub — directs to `aluc_model.c` for ALU-level work |

`known_empty_sources.txt` now tracks only the 4 deferred stubs (APB memory ×2, UART, MIPS32 ISS).
The stale entries (7 files already implemented, `crc.sv`, `hdmi.sv`) have been removed.

**Deferred C models backlog** (require dedicated implementation sprints):

| Stub | What is needed |
| --- | --- |
| `apb_memory/hvl/c_model/apb_slave_memory_c_model.c` | APB slave state machine, pstrb-masked read-modify-write |
| `apb_memory_interface/hvl/c_model/apb_slave_memory_c_model.c` | APB memory interface predictor |
| `axim_uart/hvl/c_model/uart.c` | Bit-level UART framing and baud-rate timing |
| `cpu/mips32_1/hvl/c_model/mips32_1_c_model.c` | Full MIPS32 ISS (all instruction classes, CP0, memory subsystem) |

### Priority 3: Converge directory topology

1. Decide one canonical unit depth and naming policy.
2. Flatten or normalize categories currently using nested units-of-units patterns.
3. Remove mixed-case unit naming inconsistencies.

### Priority 4: Verification coverage normalization

1. For each family, define target level:
   - L0: syntax/elab
   - L1: directed tests
   - L2: constrained-random + scoreboard
2. Publish status per unit in this README (or generated report).
3. Start with weak families: basic_synchronous_logic, display, ethernet, wishbone, system_controller_unit.

### Priority 5: CPU subsystem completion tasks

1. Complete CP0 architectural behavior beyond register-file stub:
   - exception entry/eret semantics
   - Status/Cause/EPC policy
2. Complete CP1 beyond transfer-only register-file stub:
   - FCSR
   - trap and exception contracts
   - floating op pipeline strategy
3. Replace boot-ROM stub behavior in [units/cpu/mips32_1x4/hdl/mips32_1x4.sv](units/cpu/mips32_1x4/hdl/mips32_1x4.sv) with real boot memory path.

## Current Truth by Maturity Tier

### Tier A (usable today with active verification)

1. [units/cpu/mips32_1](units/cpu/mips32_1)
2. [units/ahb/ahb_arbiter](units/ahb/ahb_arbiter)
3. large parts of [units/fifo](units/fifo)
4. selected [units/math/fixed_point](units/math/fixed_point) subunits

### Tier B (partially usable, engineering debt present)

1. [units/apb](units/apb)
2. [units/memory](units/memory)
3. [units/axis](units/axis)
4. [units/axim](units/axim)

### Tier C (prototype, inconsistent, or incomplete)

1. [units/basic_synchronous_logic](units/basic_synchronous_logic)
2. [units/display](units/display)
3. [units/ethernet](units/ethernet)
4. [units/wishbone](units/wishbone)
5. parts of [units/graphics](units/graphics)

## Recommended Next 30 Days (Execution Plan)

1. Week 1:
   - repair and validate [run_uvm_units.sh](run_uvm_units.sh)
   - add repository lints for empty files and contract compliance
2. Week 2:
   - normalize Makefile and README presence for Tier C categories
   - eliminate all empty HDL/SVH files or convert to explicit stubs
3. Week 3:
   - enforce canonical directory naming and depth
   - produce autogenerated unit inventory report
4. Week 4:
   - implement CP0/CP1 semantic milestones in CPU
   - run and publish category-level regression scoreboard

## Final Brutal Assessment

This is a high-potential IP library with real technical depth in select areas, but currently it behaves like a hybrid of:

1. production-ready islands,
2. academic/prototype experiments,
3. partially scaffolded placeholders.

Until workflow automation is repaired and unit contracts are normalized, the repository will continue to leak engineering time through ambiguity instead of converting effort into predictable delivery.
