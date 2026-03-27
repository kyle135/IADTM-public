# Unary Reduction Operators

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
- `inc/` — Makefile fragments and filelists for build integration
- `README.md` — This documentation

## Usage
- Instantiate the desired unary operator module from `hdl/` in your design or testbench.
- Use the UVM testbench in `hvl/` to verify correctness and compliance.
- Integrate with your build system using the provided filelists in `inc/`.

## Known Issues / Failing Designs
The following designs are currently failing simulation or verification:
- behavioral_unary_nand
- behavioral_unary_nor
- behavioral_unary_nxor
- behavioral_unary_or
- behavioral_unary_xnor
- behavioral_unary_xor
- structural_unary_nxor
- structural_unary_xor

Please check the implementation and testbench logs for details. Contributions and bug reports are welcome.

## Author
Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---
For more information, see the top-level project documentation or contact the maintainer.