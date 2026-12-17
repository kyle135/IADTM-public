# Computer Unit Category

This directory groups board-independent recreations of whole computer systems: a
CPU complex plus the system board, memory controller and I/O that the machine's own
boot firmware and operating system expect. It is not a standalone HDL unit; each
child system is checked against the repository unit contract independently.

Each system's top-level module is named after the system (`sgi_iris_4d340`, `sgi_iris_4d70`, ...)
and lives at `<system>/hdl/<system>.sv`. Board-specific pin-level wrappers and
synthesis projects live per target under `iadtm_fpga/<vendor>/.../<board>/`, and
pull these sources in by path.

## System Status

| System | CPU cores | Maturity | Board image | Open issues |
| --- | --- | --- | --- | --- |
| [SGI IRIS 4D/340](sgi_iris_4d340/README.md) | `mips32_1x4` with an R3000 mode (to be scoped; `aor3000`, the other candidate, was removed 2026-12-08) | No RTL; a Python reference model runs the CPU PROM through its power-on diagnostics | None | `FEAT-045` |
| [SGI IRIS 4D/70](sgi_iris_4d70/README.md) | One R2000/R2010; the core is shared with the 4D/340 decision | No RTL; a Python reference model runs the CPU PROM to the command monitor's `>>` prompt | None | `FEAT-088` |
