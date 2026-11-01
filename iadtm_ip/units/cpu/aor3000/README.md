# aor3000 - aoR3000 MIPS I Core

This unit packages the upstream aoR3000 core as an IADTM CPU IP block. The
imported RTL under `hdl/` is upstream apart from declaration order (see
[ASIC Preparation](#asic-preparation)); its original BSD license is preserved in
[LICENSE](LICENSE).

## Current Status

The complete upstream RTL hierarchy is integrated and lint-clean under
Verilator. The initial Avalon regression proves reset initiates a four-word
instruction fetch from the MIPS reset vector. Instruction retirement, data
loads/stores, interrupt delivery, TLB behavior, and cache/burst corner cases
remain outside the current verified baseline.

## Interface

The top module is `aoR3000`. It accepts `clk`, active-low `rst_n`, and a
6-bit interrupt vector. Instruction and data transactions share an Avalon
Memory-Mapped master interface:

- Outputs: `avm_address`, `avm_writedata`, `avm_byteenable`, `avm_burstcount`,
  `avm_write`, `avm_read`
- Inputs: `avm_waitrequest`, `avm_readdatavalid`, `avm_readdata`

## Verification

Run `make verilator_lint` to lint the complete upstream RTL hierarchy. Run
`make verilator_avalon_smoke` to verify that reset causes a four-word Avalon
read burst from physical address `32'h1FC0_0000`; the testbench responds with
MIPS NOPs through an always-ready memory model.

The next regression should use an Avalon responder that models returned-burst
timing precisely enough to prove instruction retirement and a data-store
transaction, before adding interrupt and MMU coverage.

## ASIC Preparation

`make librelane_prepare` elaborates `aoR3000` with yosys-slang. The upstream RTL
reads signals before it declares them, so the Makefile sets
`LIBRELANE_SLANG_OPTS := --allow-use-before-declare`. That option does not cover
parameters, so six files were reordered on 2026-11-01 (VER-018), with no change in
behavior: `pipeline/pipeline_if.v` and `pipeline/pipeline_mem.v` declare their
state-encoding `localparam`s after the port list instead of after first use, and the
four `model/model_*.v` files (two RAMs, the FIFO and the multiplier) take their
`parameter`s in a `#( ... )` header instead of the module body. The Avalon smoke still passes.
