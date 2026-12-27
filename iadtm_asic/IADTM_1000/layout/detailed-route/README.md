# IADTM_1000 trial layout: power grid, detailed routing and timing on real wires

2026-12-26 and 27. Netlist of `asic_top` at `b04fb6e6`, SKY130, 4.3 x 4.3 mm die, OpenROAD 26Q4, 10 ns clock with 0.25 ns uncertainty.
Recorded in the repository's CHANGELOG 8.07 and 8.25 and in the `mips32_1` README, section 9.2.

## Latest: wider margin and no antenna nets (2026-12-27, `wider-margin/`)

The third layout below, with one change to the design and new diodes. CHANGELOG 8.46 and 8.50.

| Check, on wires extracted from the finished route | Third layout | Now |
| --- | --- | --- |
| Shortest clock period, typical corner | 9.96 ns (0.04 ns to spare) | **9.70 ns (0.30 ns to spare)** |
| Shortest clock period, slow corner | 19.2 ns | 19.2 ns |
| Hold at typical, slow, fast | 0.17, 0.60, 0.01 ns to spare | the same |
| Nets that break the antenna rule | 79 | **0** |
| Routing rule violations | 0 | 0 |
| Signal pins not joined to their wire | not checked | 0 of 1,508,876 |
| Power grid, legal placement | connected, passes | connected, passes |

1. The cores' data `HREADY` no longer waits for the interrupt registers' address decode (`DATA_IDLE_READY`, set in `asic_top`
   only). `proof/` shows by induction that the chip's bus is always ready when idle, so nothing else changes. In the layout:
   `scripts/rewire.tcl` and `drop.tcl`. This took the margin from 0.04 to 0.27 ns; two larger gates (`eco1.tcl`) made it 0.30.
2. A diode beside each gate that broke the antenna rule: `vpins.py`, `adddiode.tcl`, `reopen.tcl`, then for the last 10 nets
   `pinbox.tcl` and `nomet1.py`, 114 diodes in all. Route and checks: `route-and-check.sh`, `conn.tcl`, `fin.tcl`.
3. Trap: the router leaves a net that already has wires alone. A new diode on it stays unconnected, and nothing reports it. Take the
   net's wires away first, and run `conn.tcl` after every route.

## Result (third layout, `third-layout/final-routed.odb.gz`)

| Check, on wires extracted from the finished route | Result |
| --- | --- |
| Shortest clock period, typical corner | 9.96 ns (0.04 ns to spare, no end point missing) |
| Shortest clock period, slow corner | 19.2 ns |
| Hold | met at typical (0.17 ns), slow (0.60 ns) and fast (0.01 ns) |
| Cache reads | 9.0 ns typical, 16.2 ns slow |
| Routing rule violations | 0 |
| Nets without wires | 0 of 456,247 |
| Power grid, legal placement | connected, passes |
| Antenna rule | 79 nets still break it (1,507 before 2,418 diodes) |

The timing libraries of the cache memories exist for the typical corner only, so slow and fast use typical values for them.

## How it got there

1. First layout, repaired with the library's wire values: 9.5 ns on paper, 12.4 ns on real wires. The library leaves out the
   coupling between neighbouring wires. `scripts/rc.tcl` has values fitted to extracted wires.
2. Second layout, with those values and a strong buffer beside each memory output: 10.16 ns, but its route stuck at about 1,200
   violations, most of them on 17 wires that crossed the data cache memories.
3. Third layout: buffers lead those wires through the gaps (`scripts/pl8.tcl`); 15 gates enlarged on the extracted wires
   (`eco1.tcl`, `eco2.tcl`); antenna diodes added to the routed chip (`antfix.tcl`, `anteco.tcl`).
   Run order: `q50.sh`, `eco1.tcl`, `eco2.tcl`, `ecoguide.py`, `q53.sh`, `antfix.tcl`, `anteco.tcl`, `ecoguide.py`, `q55.sh`.

## Open

- The power grid holds up when fed from bumps over the chip (worst drop 0.12 V at an estimated 2.2 W, checked on an earlier
  layout), not when fed from the edges.
- Not checked: on-chip variation, metal fill, LVS, reset recovery timing, equality of the repaired netlist with the design.
- 0.30 ns is about as much as two routes of one layout have differed by, so on-chip variation still needs its own check.
- The fast corner's hold margin is thin (0.01 ns).
