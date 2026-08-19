# Logical and Relational Operators

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory contains parameterized SystemVerilog modules and UVM testbenches for logical and relational operations. These modules perform true/false tests and comparisons on vector inputs.

## Supported Operators
- **!**   (Logical NOT)
- **&&**  (Logical AND)
- **||**  (Logical OR)
- **<**   (Less than)
- **<=**  (Less than or equal)
- **>**   (Greater than)
- **>=**  (Greater than or equal)
- **==**  (Equality)
- **!=**  (Inequality)

Each operator is implemented in three modeling styles:
- Behavioral
- Dataflow
- Structural

## Directory Structure
- `hdl/` — SystemVerilog source files for all logical and relational operators (snake_case naming)
- `hvl/` — UVM testbench and verification components
- `inc/` — Makefile fragments and filelists for build integration
- `README.md` — This documentation

## Usage
- Instantiate the desired logical or relational operator module from `hdl/` in your design or testbench.
- Use the UVM testbench in `hvl/` to verify correctness and compliance.
- Integrate with your build system using the provided filelists in `inc/`.

## Known Issues / Failing Designs
Please refer to simulation and testbench logs for any failing modules. Contributions and bug reports are welcome.

## Author
Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---
For more information, see the top-level project documentation or contact the maintainer.
