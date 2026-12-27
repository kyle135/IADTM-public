# IADTM_1000 with shorter paths out of the exception logic (commit 95283ae1)

`FP_COMPARE_PIPE` on, no interrupt or Machine Check in the way of a load or store, prefix adders in the
divider and for the fetch unit's next line; against the run in `../tlb-and-cache-pipes/` (0398e999).

| Stage | Typical before | Typical now | Slow before | Slow now |
|---|---|---|---|---|
| Mapped, no wires | 12.9 ns | 12.0 ns | 27.0 ns | 25.2 ns |
| Placed, estimated wires | 11.7 ns | 10.9 ns | 22.8 ns | 20.2 ns |
| With a global route | 12.2 ns | 11.3 ns | 23.4 ns | 22.6 ns |
| Cache reads only, global route | 8.6 ns | 8.0 ns | 15.9 ns | 15.6 ns |

The target of 10 ns is still missed. Slowest now, routed: CP0's current ASID, through the instruction TLB
and the fetch, into the next fetch address (11.3 typical, 22.6 slow); then the data watchpoint's address
compare, through one core's bus request and the shared data bus, into the other cores' D-caches (10.8).

- The clock cost is one clock for each C.cond.S, ABS.S and NEG.S. `perf_report` counts the same clocks as
  before; its programs use no FP.
- Two paths left the timing setup, in `scripts/sta_sram2.tcl`: FCSR's rounding mode, which feeds only the
  25-clock FP operations, and one of the two clocks of an FP compare. The rounding mode set the slow
  corner's 22.8 ns of the last placement, so part of that row's gain is this; the routed rows of the last run
  were set by other paths. The compare's first clock takes 5.4 and 10.1 ns, mapped.
- Global route overflows: 611 (26 before), 410 of them on met2. Not shown to be routable.
- One placement run each, so small differences mean little.
- Not done: clock tree, power grid, hold, detailed routing.

`trace.log`: what feeds each gate of the two slowest placed paths. `proofs/`: the equivalence proofs and the
SAT proof of the load and store rule. `scripts/`: the flow, with the cloud container's paths.
