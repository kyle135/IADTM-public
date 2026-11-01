# Bitwise Combinational Logic

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory contains parameterized SystemVerilog modules and UVM testbenches for bitwise combinational logic operations. All files use snake_case naming for consistency.

## Supported Bitwise Operators
- **&**   (Bitwise AND)
- **|**   (Bitwise OR)
- **^**   (Bitwise XOR)
- **~**   (Bitwise NOT)
- **~&**  (Bitwise NAND)
- **~|**  (Bitwise NOR)
- **^~** or **~^** (Bitwise XNOR)
- **<<**  (Shift left)
- **>>**  (Shift right)

Each operator is implemented in three modeling styles:
- Behavioral
- Dataflow
- Structural

## Directory Structure
- `hdl/` — SystemVerilog source files for all bitwise operators (snake_case naming)
- `hvl/` — UVM testbench and verification components
- `inc/` — Makefile fragments and filelists for build integration
- `README.md` — This documentation

## Usage
- Instantiate the desired bitwise operator module from `hdl/` in your design or testbench.
- Use the UVM testbench in `hvl/` to verify correctness and compliance.
- Integrate with your build system using the provided filelists in `inc/`.

## Verilator Check

`make verilator_all` runs `bit_wise_shift_mux_tb`, checking both select values,
combinational operand updates, and selection changes without a clock (4 checks).

## Known Issues / Failing Designs
Please refer to simulation and testbench logs for any failing modules. Contributions and bug reports are welcome.

## Author
Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---
For more information, see the top-level project documentation or contact the maintainer.
