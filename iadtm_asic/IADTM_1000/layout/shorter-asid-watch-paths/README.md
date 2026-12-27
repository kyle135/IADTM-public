# IADTM_1000 with the TLB's ASID compare and the Watch compare registered (commit 61e89a5d)

Against the run in `../shorter-exception-paths/` (95283ae1). No clocks added. This netlist also has the FP
branch fix, ce12730c.

| Stage | Typical before | Typical now | Slow before | Slow now |
|---|---|---|---|---|
| Mapped, no wires | 12.0 ns | 12.3 ns | 25.2 ns | 23.9 ns |
| Placed, estimated wires | 10.9 ns | 10.2 ns | 20.2 ns | 19.6 ns |
| With a global route | 11.3 ns | 11.5 ns | 22.6 ns | 21.5 ns |
| Cache reads only, global route | 8.0 ns | 8.6 ns | 15.6 ns | 15.6 ns |

The 10 ns target is still missed, and the typical figure after the route estimate is no better.

- The two paths are gone. Placed, typical: from CP0's registers at most 8.3 ns, and from the data address
  6.9 ns. Before, routed, they were 11.3 ns (ASID) and 10.8 ns (Watch).
- Slowest after the route: the fetch address through the instruction TLB into the I-cache's SRAM address, in
  core 3. It is 8.6 ns placed and 11.5 ns routed: the route, not the logic, adds 2.9 ns, on small cells that
  drive long wires. Nothing repairs timing after the route in this flow.
- Global route overflows: 2,214 (611 before), 1,323 of them on met2. Not shown to be routable. The detours
  they force are the likely cause of the longer wires; that was not measured net by net.
- Slowest placed: MFC1's FPU register number, through the register file, into the ALU result (10.2 ns).
- One placement run each, so small differences mean little.
- Not done: clock tree, power grid, hold, detailed routing.

`proofs/`: the registered ASID match equals the comparison (p_mmu, p_cp0); both units unchanged at their
defaults (mmu8, cp08). `scripts/`: the flow, with the cloud container's paths.
