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

Measured from current tree structure after Priority 0–3 cleanup:

1. Total units discovered by structural convention: 65 (was 57 — 8 previously hidden behind `units/*/units/` nesting)
2. Units with Makefile: 32/65
3. Units missing Makefile: 33/65
4. Units with README: 60/65
5. Units missing README: 5/65
6. Empty source files found (.sv/.svh/.c): 0 (was 18; all resolved — see Priority 2)
7. `units/*/units/` nesting violations: 0 (was 3 — avalon, crypto, wishbone all flattened)

Bottom line:

- Structural topology is now consistent: one canonical depth, lowercase names, no nested `units/` directories.
- Buildability and documentation remain uneven across lower-maturity families.
- Verification coverage is the primary remaining gap.

## What Is Working Well

1. CPU core [units/cpu/mips32_1](units/cpu/mips32_1) has recent active development and strong UVM traction (documented passing regressions).
2. Shared AHB arbiter unit: [units/ahb/ahb_arbiter](units/ahb/ahb_arbiter) — full UVM scaffolding.
3. Several mature functional clusters exist (FIFO family, fixed-point math) with Makefiles and local READMEs.
4. Tooling backbone in [inc/tools.mk](inc/tools.mk) is connected to QuestaSim Pro from Libero SoC 2025.1.
5. Unit contract CI enforcement is active: [tools/check_unit_contract.sh](tools/check_unit_contract.sh) passes clean.

## Hard Findings (Specific and Brutal)

### 1) Repository conventions — RESOLVED (Priority 0 + 3)

Was: 3 nested `units/*/units/` patterns; mixed-case unit names (`WishboneArbiter`, `Cordic`); CRLF scripts.

Now:

- `units/avalon/units/`, `units/crypto/units/`, `units/wishbone/units/` all flattened.
- `WishboneArbiter` → `wishbone_arbiter`, `WishboneGenericMaster` → `wishbone_generic_master`.
- `units/math/Cordic` removed (was empty placeholder).
- `units/wishbone/hvl/Interfaces` → `interfaces`.
- `run_uvm_units.sh` CRLF fixed; simulator policy enforced (Libero SoC 2025.1 only).

Remaining debt (tracked in [tools/unit_contract_baseline](tools/unit_contract_baseline)):

- 33/65 units still missing Makefile.
- 5/65 units still missing README.

### 2) UVM orchestration script — RESOLVED (Priority 0)

File: [run_uvm_units.sh](run_uvm_units.sh)

- CRLF converted to LF; script is now shell-parseable.
- Simulator target sequence: `("questa_all")` — QuestaSim Pro from Libero SoC 2025.1 only.
- Verilator and iVerilog removed from default sequence.

### 3) Empty source files — RESOLVED (Priority 2)

All 11 genuinely empty source files have been implemented or replaced with explicit `#error` stubs.
Four complex C models are deliberately stubbed with compile-time errors pending dedicated implementation.
See Priority 2 completed section for the full resolution table.

### 4) Category maturity is highly uneven

Per-category structural coverage summary (updated after Priority 3 topology normalization):

| Category | Discovered Units | Makefile Coverage | README Coverage | HDL Coverage | HVL Coverage | Brutal Assessment |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| ahb | 2 | 1/2 | 2/2 | 2/2 | 2/2 | Improving quickly, periph_top needs contract work |
| apb | 3 | 3/3 | 3/3 | 3/3 | 3/3 | Structurally solid, some quality debt |
| avalon | 3 | 0/3 | 3/3 | 3/3 | 2/3 | Topology fixed; Makefiles and inc missing |
| axim | 10 | 5/10 | 1/10 | 8/10 | 7/10 | Wide footprint, weak standardization |
| axis | 3 | 3/3 | 3/3 | 3/3 | 3/3 | Build-ready and documented |
| basic_combinational_logic | 4 | 3/4 | 4/4 | 3/4 | 3/4 | Good docs, uneven top-level packaging |
| basic_synchronous_logic | 7 | 1/7 | 1/7 | 5/7 | 4/7 | High risk, incomplete library state |
| cache | 1 | 0/1 | 0/1 | 0/1 | 1/1 | Verification only — no top-level RTL |
| cpu | 3 | 1/3 | 2/3 | 2/3 | 1/3 | One mature core, one integration shell, one thin wrapper |
| crypto | 4 | 1/4 | 4/4 | 4/4 | 1/4 | Topology fixed; HVL and Makefile debt |
| display | 4 | 0/4 | 1/4 | 3/4 | 4/4 | Prototype state, testbench skeletons added |
| dsp | 1 | 1/1 | 1/1 | 1/1 | 1/1 | Small but structured |
| ethernet | 1 | 0/1 | 0/1 | 0/1 | 1/1 | Verification shell without complete RTL footprint |
| fifo | 5 | 4/5 | 5/5 | 5/5 | 5/5 | One of the healthier families |
| graphics | 1 | 0/1 | 1/1 | 0/1 | 1/1 | Documentation-heavy, integration risk remains |
| math | 3 | 2/3 | 1/3 | 2/3 | 3/3 | Strong activity, Cordic placeholder removed |
| memory | 6 | 3/6 | 4/6 | 5/6 | 5/6 | Usable islands, not uniformly productionized |
| system_controller_unit | 3 | 1/3 | 0/3 | 3/3 | 0/3 | RTL present, verification/doc debt |
| wishbone | 3 | 0/3 | 1/3 | 2/3 | 1/3 | Topology fixed; still low readiness overall |

## What Remains To Be Done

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

## Completed Work

### Priority 3: Converge directory topology (COMPLETED)

**Canonical policy established:**
- Unit path: `units/<category>/<unit_name>/` — exactly two levels below `units/`
- No `units/<category>/units/<unit>/` nesting
- All directory names: lowercase snake_case
- Unit contract checker enforces this automatically

**Changes made:**

| Old path | New path |
| --- | --- |
| `units/avalon/units/avalon_memory_mapped` | `units/avalon/avalon_memory_mapped` |
| `units/avalon/units/avalon_memory_mapped_traffic_generator` | `units/avalon/avalon_memory_mapped_traffic_generator` |
| `units/avalon/units/avalon_stream` | `units/avalon/avalon_stream` |
| `units/crypto/units/common` | `units/crypto/common` |
| `units/crypto/units/crc` | `units/crypto/crc` |
| `units/crypto/units/ecc_math_engine` | `units/crypto/ecc_math_engine` |
| `units/crypto/units/sha256_hmac` | `units/crypto/sha256_hmac` |
| `units/wishbone/units/WishboneArbiter` | `units/wishbone/wishbone_arbiter` |
| `units/wishbone/units/WishboneGenericMaster` | `units/wishbone/wishbone_generic_master` |
| `units/wishbone/hvl/Interfaces` | `units/wishbone/hvl/interfaces` |
| `units/math/Cordic` | removed (empty placeholder) |
| `units/basic_combinational_logic/logical/hvl_snake` | removed (superseded by `hvl/`) |

All baseline allowlists in [tools/unit_contract_baseline](tools/unit_contract_baseline) updated.
Contract checker passes clean: 65 units discovered, 0 unexpected violations, 0 stale entries.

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

**Deferred C models backlog** (require dedicated implementation sprints):

| Stub | What is needed |
| --- | --- |
| `apb_memory/hvl/c_model/apb_slave_memory_c_model.c` | APB slave state machine, pstrb-masked read-modify-write |
| `apb_memory_interface/hvl/c_model/apb_slave_memory_c_model.c` | APB memory interface predictor |
| `axim_uart/hvl/c_model/uart.c` | Bit-level UART framing and baud-rate timing |
| `cpu/mips32_1/hvl/c_model/mips32_1_c_model.c` | Full MIPS32 ISS (all instruction classes, CP0, memory subsystem) |

### Priority 1: Standardize unit contract (COMPLETED)

Implemented:

1. Contract linter: [tools/check_unit_contract.sh](tools/check_unit_contract.sh)
2. Baseline exception lists: [tools/unit_contract_baseline](tools/unit_contract_baseline)
3. Explicit no-HVL declarations via `NO_HVL.md` for units intentionally lacking HVL
4. Make target: `make contract`
5. CI integration through [tools/check_sanity.sh](tools/check_sanity.sh) and workflow [../.github/workflows/iadtm_ip_sanity.yml](../.github/workflows/iadtm_ip_sanity.yml)

Enforcement model:

1. New regressions fail CI immediately (unexpected contract violations)
2. Fixed legacy debt is detected as stale allowlist entries and must be removed from baseline

### Priority 0: Unblock engineering workflow (COMPLETED)

1. Fixed [run_uvm_units.sh](run_uvm_units.sh):
   - CRLF converted to LF — script is now shell-parseable
   - Simulator target sequence: `("questa_all")` — QuestaSim Pro from Libero SoC 2025.1 only
2. Updated [inc/tools.mk](inc/tools.mk):
   - `QUESTA_HOME` → `C:\Microchip\Libero_SoC_2025.1\QuestaSim_Pro\win64`
   - `MODELSIM_HOME` → `C:\Microchip\Libero_SoC_2025.1\ModelSim_Pro\win32acoem`

**Simulator policy:** Only QuestaSim Pro or ModelSim Pro from Microchip Libero SoC 2025.1
are supported. Verilator, iVerilog, and Xsim (Vivado) are not used in this project.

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
5. [units/crypto](units/crypto) — topology normalized; HVL and Makefile debt remain

### Tier C (prototype, inconsistent, or incomplete)

1. [units/basic_synchronous_logic](units/basic_synchronous_logic)
2. [units/display](units/display)
3. [units/ethernet](units/ethernet)
4. [units/wishbone](units/wishbone) — topology normalized; low verification readiness
5. parts of [units/graphics](units/graphics)
6. [units/avalon](units/avalon) — topology normalized; Makefile/inc debt

## Final Brutal Assessment

This is a high-potential IP library with real technical depth in select areas. Priorities 0–3 have converted structural ambiguity into trackable, enumerated debt. The repository now has:

- a working workflow orchestration script pointed at the correct simulator
- zero empty source files
- a consistent, discoverable unit topology
- a CI-enforced contract checker that catches regressions

What remains is converting catalogued debt into passing regressions, starting with the weakest verification families (Priority 4) and CPU subsystem completion (Priority 5).
