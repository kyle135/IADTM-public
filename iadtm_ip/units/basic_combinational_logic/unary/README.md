# Unary Reduction Operators

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory contains parameterized SystemVerilog modules and UVM testbenches for unary reduction operations. These modules reduce a vector input to a single-bit output using various logic operations.

## Supported Operators
- **&**  (AND reduction)
- **~&** (NAND reduction)
- **|**  (OR reduction)
- **~|** (NOR reduction)
- **^**  (XOR reduction)
- **~^** or **^~** (XNOR reduction)

Each operator is implemented in three modeling styles:
- Behavioral
- Dataflow
- Structural

## Directory Structure
- `hdl/` — SystemVerilog source files for all unary operators (snake_case naming)
- `hvl/` — UVM testbench and verification components
  - `Unary_tb.sv` — Top-level test bench that instantiates every behavioral DUT
  - `unary_hvl_pkg.sv` — Package that aggregates all UVM verification classes
  - `interface/`, `config/`, `sequence_items/`, `sequence/`, `sequencer/`
  - `driver/`, `monitor/`, `agent/`, `score_board/`, `environment/`, `test/`
- `inc/` — Makefile fragments and filelists for build integration
- `README.md` — This documentation

## Verification
The `hvl/` tree implements a self-checking UVM environment:
- **`unary_config`** — selects which reduction operator the scoreboard checks
  via the `dut` string (`unary_and`, `unary_nand`, `unary_or`, `unary_nor`,
  `unary_xor`, `unary_xnor`, `unary_nxor`).
- **`unary_sequence`** — drives 32 random vectors plus the deterministic
  all-zero and all-one corner cases.
- **`unary_scoreboard`** — computes the expected reduction (`&a`, `~&a`,
  `|a`, `~|a`, `^a`, `~^a`) and reports PASS/FAIL per transaction. It also
  samples an `a`/`c` covergroup.
- **`Unary_tb`** — accepts the `DUT`, `MODEL`, and `N` parameters and muxes
  the corresponding behavioral output onto `intf.c`. The final block prints
  `SIMULATION PASS` / `SIMULATION FAIL` and the UVM error count.

## Usage
- Instantiate the desired unary operator module from `hdl/` in your design or testbench.
- Run the UVM testbench in `hvl/` to verify correctness:
  ```
  make -C iadtm_ip/units/basic_combinational_logic/unary questa_all   # Questa
  make -C iadtm_ip/units/basic_combinational_logic/unary xilinx_all   # Vivado
  ```
  Override the operator under test via the `DUT` parameter (e.g. `-gDUT=unary_xor`).
- Integrate with your build system using the provided filelists in `inc/`.

## Author
Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---
For more information, see the top-level project documentation or contact the maintainer.

## Revision History
| Version | Date       | Commit    | Author | Notes                                                            |
|---------|------------|-----------|--------|------------------------------------------------------------------|
| v1.0    | 2026-03-27 | `7cbd125` | KDG    | Initial stubs and documentation for unary reduction operators.   |
| v1.1    | 2026-05-07 | `95eee48` | KDG    | Implemented all 7 behavioral reduction operators (and/nand/or/nor/xor/xnor/nxor). |
| v2.0    | 2026-05-14 | `442c02a` | KDG    | Added UVM verification environment and documented `hvl/` layout, scoreboard checks, and `make` invocation. |
