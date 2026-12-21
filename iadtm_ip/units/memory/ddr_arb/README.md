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
controller back-pressure, and back-to-back transactions. Re-run on 2026-10-25 under
Verilator 5.048: 29 passed, 0 failed (the same 29 checks pass under Icarus).

## Interfaces

- Two 32-bit AHB-Lite request ports for instruction and data traffic
- One 64-bit AXI-Stream PCIe TLP receive/transmit path
- One 256-bit MIG-style application interface

`mips32_1x2` and the IADTM_1000 ASIC place DDR at physical `0x0000_0000` (`kseg0` `0x8000_0000`); this
block ignores address bits `[31:29]`. Address bits `[4:2]` select one of eight 32-bit lanes in each 256-bit memory word.

Byte and halfword AHB writes (`HSIZE` 0 and 1) mask the other bytes of the 32-bit
word. Before 2026-12-21 `HSIZE` was ignored and the whole word was written.

## Verification

```bash
make verilator_smoke
```

The testbench is in `hvl/ddr_arb_tb.sv` and contains 22 directed
tests.

## Integration Notes

- The arbiter is synthesizable; a physical DDR PHY/controller is not included.
- The IADTM_1000 ASIC currently black-boxes its DDR controller.
- A future liteDRAM-native adapter may replace the MIG-style boundary without
  changing the CPU-side AHB contract.
