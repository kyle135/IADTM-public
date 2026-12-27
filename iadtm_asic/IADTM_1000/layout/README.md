# IADTM_1000 trial layouts: scripts and reports

The scripts that placed, routed and timed `asic_top` on SKY130, and the reports they gave, 2026-12-23 to 27.
These are records of trial runs, not a flow you can start with `make`, and the layout is not finished:
see "Open" in [`detailed-route/README.md`](detailed-route/README.md).

**Newest result:** [`detailed-route/wider-margin/`](detailed-route/README.md), a detail-routed layout at 9.70 ns
typical against a 10 ns target, 19.2 ns at the slow corner, with no routing or antenna violations.

## Folders, oldest first

| Folder | What it holds |
| --- | --- |
| [`full-four-core/`](full-four-core/README.md) | First mapping of the four-core chip, caches as flip-flops |
| [`logic-only/`](logic-only/README.md) | The same without the cache memories |
| [`sram-macros/`](sram-macros/README.md) | Caches as SRAM macros |
| [`path-splits/`](path-splits/README.md) | Data address and I-cache hit check split; synthesis scripts |
| [`trial-placement/`](trial-placement/README.md) | First placement |
| [`fast-adders/`](fast-adders/README.md) | Prefix adders |
| [`tlb-and-cache-pipes/`](tlb-and-cache-pipes/README.md) | TLB and D-cache checks registered |
| [`shorter-exception-paths/`](shorter-exception-paths/README.md) | Exception and FP compare paths, with proofs |
| [`shorter-asid-watch-paths/`](shorter-asid-watch-paths/README.md) | ASID and Watch compares registered, with proofs |
| [`clear-memory-gaps/`](clear-memory-gaps/README.md) | No cells between the memories; repair after the route |
| [`shorter-tied-paths/`](shorter-tied-paths/README.md) | Paths that were tied for slowest, shortened |
| [`clock-tree/`](clock-tree/README.md) | Clock tree and hold repair |
| [`fast-cell-adders/`](fast-cell-adders/README.md) | Adders made of library cells |
| [`detailed-route/`](detailed-route/README.md) | Power grid, detailed routing, timing on extracted wires |

**Every placed or globally routed period before `detailed-route/` is about 2.5 ns too short.** The library's wire
values leave out the coupling between neighbouring wires; `detailed-route/scripts/rc.tcl` has fitted ones.

## Before you run a script

- They are kept exactly as they ran, so their paths are those of the machine they ran on (`/root/asic/...`, `/tmp/...`).
  Change these first. Each folder's README names the scripts and their order.
- They ran with OpenROAD 26Q4, LibreLane 3.0.17 and a conda copy of the PDK, not the versions in
  [`../syn/tools.lock`](../syn/tools.lock).
- `ant.tcl`, which `detailed-route`'s run scripts call for the antenna check, was not saved and has to be written
  again. `timenl.sh`, called by `tlb-and-cache-pipes/scripts/pl6.sh`, was not saved either; later runs used `timenl2.sh`.
- Files such as `fp.sdc`, `dump.tcl` and `pic.js` in a run's own directory are written by the scripts.

## What is not here

The layout databases (`*.odb.gz`), routing guides (`route.guide.gz`) and pictures (`placement.png`) that the
READMEs mention, about 1.5 GB, are kept outside the repository. Without the databases a layout can't be opened or
re-timed from here, only built again. The two largest constraint files are compressed (`cts.sdc.gz`).
