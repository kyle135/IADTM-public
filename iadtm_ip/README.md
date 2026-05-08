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

| Metric | Count |
| --- | ---: |
| Total units | 65 |
| Units with Makefile | 32 |
| Units missing Makefile | 33 |
| Units with README | 60 |
| Units missing README | 5 |
| Empty source files | 0 |
| `units/*/units/` nesting violations | 0 |

## Category Maturity

| Category | Units | Makefile | README | HDL | HVL | Assessment |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| ahb | 2 | 1/2 | 2/2 | 2/2 | 2/2 | Improving quickly; periph_top needs contract work |
| apb | 3 | 3/3 | 3/3 | 3/3 | 3/3 | Structurally solid, some quality debt |
| avalon | 3 | 0/3 | 3/3 | 3/3 | 2/3 | Makefiles and inc missing |
| axim | 10 | 5/10 | 1/10 | 8/10 | 7/10 | Wide footprint, weak standardization |
| axis | 3 | 3/3 | 3/3 | 3/3 | 3/3 | Build-ready and documented |
| basic_combinational_logic | 4 | 3/4 | 4/4 | 3/4 | 3/4 | Good docs, uneven top-level packaging |
| basic_synchronous_logic | 7 | 1/7 | 1/7 | 5/7 | 4/7 | High risk, incomplete library state |
| cache | 1 | 0/1 | 0/1 | 0/1 | 1/1 | Verification only — no top-level RTL |
| cpu | 3 | 1/3 | 2/3 | 2/3 | 1/3 | One mature core, one integration shell, one thin wrapper |
| crypto | 4 | 1/4 | 4/4 | 4/4 | 1/4 | HVL and Makefile debt |
| display | 4 | 0/4 | 1/4 | 3/4 | 4/4 | Prototype state |
| dsp | 1 | 1/1 | 1/1 | 1/1 | 1/1 | Small but structured |
| ethernet | 1 | 0/1 | 0/1 | 0/1 | 1/1 | Verification shell without complete RTL |
| fifo | 5 | 4/5 | 5/5 | 5/5 | 5/5 | One of the healthier families |
| graphics | 1 | 0/1 | 1/1 | 0/1 | 1/1 | Integration risk remains |
| math | 3 | 2/3 | 1/3 | 2/3 | 3/3 | Strong activity |
| memory | 6 | 3/6 | 4/6 | 5/6 | 5/6 | Usable islands, not uniformly productionized |
| system_controller_unit | 3 | 1/3 | 0/3 | 3/3 | 0/3 | RTL present, verification/doc debt |
| wishbone | 3 | 0/3 | 1/3 | 2/3 | 1/3 | Low verification readiness |

## Current Maturity Tiers

### Tier A — usable today with active verification

1. [units/cpu/mips32_1](units/cpu/mips32_1)
2. [units/ahb/ahb_arbiter](units/ahb/ahb_arbiter)
3. Large parts of [units/fifo](units/fifo)
4. Selected [units/math/fixed_point](units/math/fixed_point) subunits

### Tier B — partially usable, engineering debt present

1. [units/apb](units/apb)
2. [units/memory](units/memory)
3. [units/axis](units/axis)
4. [units/axim](units/axim)
5. [units/crypto](units/crypto) — HVL and Makefile debt remain

### Tier C — prototype, inconsistent, or incomplete

1. [units/basic_synchronous_logic](units/basic_synchronous_logic)
2. [units/display](units/display)
3. [units/ethernet](units/ethernet)
4. [units/wishbone](units/wishbone) — low verification readiness
5. Parts of [units/graphics](units/graphics)
6. [units/avalon](units/avalon) — Makefile/inc debt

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
| system_controller_unit | `clock_generator` | simulation-only clock generator (UVM macros, not synthesizable) | N/A — sim utility | L0 | deferred |
| system_controller_unit | `performance_counter` | CDC design; depends on missing `rtl_common.vh` | N/A — unresolvable dependency | L0 | blocked |

#### Open items

- **performance_counter** (blocked): Resolve or provide the missing `rtl_common.vh` dependency before HVL can be written.
- **wishbone_generic_master** (deferred): Decide whether the port-only stub gets a real implementation before scheduling verification work.
- **clock_generator** (deferred): Simulation-only utility — revisit if a synthesizable version is ever added.

### Priority 5: CPU subsystem completion

1. Complete CP0 architectural behavior beyond register-file stub:
   - Exception entry/eret semantics
   - Status/Cause/EPC policy

2. Complete CP1 beyond transfer-only register-file stub:
   - FCSR
   - Trap and exception contracts
   - Floating op pipeline strategy

3. Replace boot-ROM stub behavior in [units/cpu/mips32_1x2/hdl/mips32_1x2.sv](units/cpu/mips32_1x2/hdl/mips32_1x2.sv) with real boot memory path.

### Deferred C model stubs

Four C models are stubbed with `#error` pending dedicated implementation:

| Stub | What is needed |
| --- | --- |
| `apb/apb_memory/hvl/c_model/apb_slave_memory_c_model.c` | APB slave state machine, pstrb-masked read-modify-write |
| `apb/apb_memory_interface/hvl/c_model/apb_slave_memory_c_model.c` | APB memory interface predictor |
| `axim/axim_uart/hvl/c_model/uart.c` | Bit-level UART framing and baud-rate timing |
| `cpu/mips32_1/hvl/c_model/mips32_1_c_model.c` | Full MIPS32 ISS (all instruction classes, CP0, memory subsystem) |
