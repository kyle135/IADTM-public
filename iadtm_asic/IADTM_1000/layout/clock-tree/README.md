# IADTM_1000 with a clock tree: about 10.0 ns typical, right on the target

Same 4.3 × 4.3 mm die and memory places as `../shorter-tied-paths/`. One clock drives 36,945 registers and
both clock pins of the 32 memories. The figures include 0.25 ns of clock uncertainty on top of the real tree.

| Layout | Netlist | Repaired on its own route, typical | Fresh route, typical / slow | Folder |
|---|---|---|---|---|
| No clock tree | `b42872f0` | 9.95 ns | 9.97 / 20.06 ns | `../shorter-tied-paths/` |
| First tree, 6,591 buffers | `b42872f0` | 10.32 ns | 10.63 / 20.30 ns | `first-tree/` |
| Leaner tree, 2,808 buffers | `b42872f0` | 9.89 ns | 10.15 / 19.76 ns | `leaner-tree/` |
| Leaner tree, new netlist | `847e8b45` | 9.90 ns | 9.98 / 20.93 ns | `first-repair/` |
| **The same, repaired once more** | `847e8b45` | **9.70 ns** | **10.01 / 20.02 ns** | here |

- **The margin does not survive for certain.** On the wires it was repaired on, the layout has 0.3 ns to spare;
  routed again from scratch, one path misses by 0.01 ns. Two routes of one layout differ by up to 0.3 ns.
- **Hold is met** at the typical, slow and fast corners, after about 90 to 150 small hold buffers.
  The memories have only a typical timing model, which stands in at all corners.
- **Skew:** 0.32 ns between the earliest and the latest clock pin, 0.50 ns with the first tree.
- **What won time back:** half the clock buffers (bigger clusters), critical nets routed on the upper metal
  layers (`-resistance_aware`), and one design change (CHANGELOG 7.59): Status.FR no longer starts the paths
  that missed. An MFHC1 right behind a write of Status takes one clock more.
- **No overflows.** Cache reads take 7.8 ns typical, 14.5 slow.
- **What is left:** the wait that makes an FPU register be read again, into the other cores' stores. The fast
  adders are also slower than they need be: mapping for area leaves a chain of about 36 gates (2.3 ns) in them.
- **Not done:** power grid, detailed routing, reset tree, on-chip variation. The FPU's 25-clock paths and the
  resets are left out. The netlist after repair was not proven equal.

`placement.png` shows the clock tree in pink. `scripts/` has every step: `pl3h.tcl`, `ctsv.tcl`, `flow4.tcl`,
`flow5.tcl`, `leg.tcl`, `post4.tcl`.
