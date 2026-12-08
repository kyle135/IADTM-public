# zbt_sram_controller

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Generic synchronous ZBT/NoBL SRAM controller plus a walking-address/data-pattern
BIST, used by the ML505 board's Gate 3.

- Controller: `hdl/zbt_sram_controller.sv`
- BIST: `hdl/sram_walking_bist.sv`

## Scope

`zbt_sram_controller` drives a ZBT SRAM in random-access mode (ADV_LD# held
low, no burst): one address/control phase per requested cycle. ZBT writes are
late writes, so the write data goes out `WRITE_LATENCY` edges after the address
(2 for pipelined parts, 1 for flow-through), and read data is captured
`READ_LATENCY` edges after the address, with `o_rdata_valid` the cycle after.
OE# is low whenever the controller is not driving DQ. The ML505's SRAM was
measured as pipelined (write data 2 edges after the address, read data one SRAM
clock after it, byte enables with the address) by `ml505_sram_probe`.

The core's outputs are combinational from its command inputs and it samples
`i_sram_dq` with `i_clk`. Board I/O timing (IOB registers, clock phase, the
read-capture edge) belongs in the board top level: the ML505 registers every
SRAM pin in its IOB, inverts the forwarded SRAM clock, captures DQ with an IDDR
and runs this core with `READ_LATENCY = 4`; see
[`ml505_xc5vlx50t`](../../../../iadtm_fpga/xilinx/ml505_xc5vlx50t/README.md).
The core does not use the SRAM's clock-feedback output.

`sram_walking_bist` is written against the generic
`i_req/i_wr_en/i_addr/i_byte_en/i_wdata` + `o_rdata/o_rdata_valid` command
shape, not specifically against `zbt_sram_controller`, so it can drive any
memory controller with that interface. Its walking-address phase writes each
address as data at address 0 and at every single-bit address (`AW + 1`
addresses), so each address line is high on its own once; it replaced a
64-address stride walk that left the low address lines untested.

## Known Issues / TODO

- Bench: `hvl/zbt_sram_controller_tb.sv` (`make verilator_all`, passes in Verilator 5.48) runs the controller against a pipelined ZBT model at read/write latencies (1,1) to (4,4), checking every read's data and latency, the control decode and bus contention, and `sram_walking_bist` with a clean SRAM, data bit 20 stuck at 0 (pattern phase fails) and address bit 3 open (walk phase fails).
- Also checked in a full-chip ML505 simulation against
  a pipelined ZBT model (`zbt_sram_controller` and `sram_walking_bist` pass
  with 0 protocol violations; the previous zero-latency controller had 140).
