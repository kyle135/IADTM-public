# zbt_sram_controller

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Generic synchronous ZBT/NoBL SRAM controller plus a walking-address/data-pattern
BIST, used by the ML505 board's Gate 3.

- Controller: `hdl/zbt_sram_controller.sv`
- BIST: `hdl/sram_walking_bist.sv`

## Scope

`zbt_sram_controller` drives a ZBT SRAM in random-access mode (ADV_LD# held
low, no burst): one address/control phase per requested cycle, zero-latency
writes, one-cycle-later reads. It is a functional/protocol reference only -
it does **not** compensate for PCB trace delay using the SRAM's clock
feedback output. A board that needs that compensation at its target clock
rate should add it in the board-specific top level with vendor I/O
primitives (e.g. Xilinx IDDR/ODDR), not in this core.

`sram_walking_bist` is written against the generic
`i_req/i_wr_en/i_addr/i_byte_en/i_wdata` + `o_rdata/o_rdata_valid` command
shape, not specifically against `zbt_sram_controller`, so it can drive any
memory controller with that interface.

## Known Issues / TODO

- No HVL testbench yet (see `NO_HVL.md`).
- No PCB-trace-delay compensation (see above); revisit once real ML505
  hardware timing data is available.
