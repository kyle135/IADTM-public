# aor3000 - aoR3000 MIPS I Core

This unit packages the upstream aoR3000 core as an IADTM CPU IP block. The
imported RTL remains unmodified under `rtl/`; its original BSD license is
preserved in [LICENSE](LICENSE).

## Interface

The top module is `aoR3000`. It accepts `clk`, active-low `rst_n`, and a
6-bit interrupt vector. Instruction and data transactions share an Avalon
Memory-Mapped master interface:

- Outputs: `avm_address`, `avm_writedata`, `avm_byteenable`, `avm_burstcount`,
  `avm_write`, `avm_read`
- Inputs: `avm_waitrequest`, `avm_readdatavalid`, `avm_readdata`

## Verification

Run `make verilator_lint` to lint the complete upstream RTL hierarchy. This
initial import intentionally does not alter the upstream core or add a bus
model; a directed Avalon memory smoke test is the next integration step.