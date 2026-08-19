# MIG-Style DDR Arbiter

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

`ddr_arb` arbitrates CPU instruction, CPU data, and PCIe DMA requests onto
a 256-bit MIG-style native memory interface. It is board-independent RTL used
by the IADTM_1000 ASIC integration while the external DDR controller remains a
black box.

## Maturity

**Simulation Verified.** The retained directed testbench covers all eight
32-bit lanes of the 256-bit memory word, reads, writes, round-robin arbitration,
controller back-pressure, and back-to-back transactions. This migration did
not re-run the simulation because Icarus Verilog is not installed in the audit
environment.

## Interfaces

- Two 32-bit AHB-Lite request ports for instruction and data traffic
- One 64-bit AXI-Stream PCIe TLP receive/transmit path
- One 256-bit MIG-style application interface

The CPU-visible DDR window begins at `0x8000_0000`. Address bits
`[4:2]` select one of eight 32-bit lanes in each 256-bit memory word.

## Verification

```bash
make iverilog_smoke
```

The testbench is in `hvl/ddr_arb_tb.sv` and contains 21 directed
tests.

## Integration Notes

- The arbiter is synthesizable; a physical DDR PHY/controller is not included.
- The IADTM_1000 ASIC currently black-boxes its DDR controller.
- A future liteDRAM-native adapter may replace the MIG-style boundary without
  changing the CPU-side AHB contract.
