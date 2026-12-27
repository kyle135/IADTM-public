# IADTM_1000 trial placement (netlist of 26e87540)

| Stage | Typical | Slow | Wires |
|-------|---------|------|-------|
| Mapped, before placement | 15.7 ns | 32.2 ns | none |
| Placed and repaired | 13.6 ns | 25.9 ns | estimated from the placement |
| With a global route | 14.5 ns | 26.8 ns | estimated routes, 1,464 overflows |

Cache reads: 13.2 ns typical, 25.5 ns slow with the global route. Target: 10 ns.
Slowest path: RD-stage program counter, branch-target ripple adder (about 9.5 ns typical), fetch address, I-cache memory.

Left out: clock and reset trees, power grid, hold, detailed routing, the DDR2 and PCIe black boxes, FPU multicycle paths.
The SRAM library's 0.04 ns maximum edge was relaxed to 1.5 ns, and its typical timing is used at both corners.

- `placement.png`: cache memories and registers by core. `placed.odb.gz`: the OpenROAD database.
- `pl.tcl`, `unbuf.py`, `post.tcl`, `hdr.tcl`: the scripts, with the cloud container's paths.
