# Consoles Unit Category

This directory groups board-independent game console cores (CPU/PPU/VDP/etc.
integration, not a single processor). It is not a standalone HDL unit; each
child console is checked against the repository unit contract independently.

Each console's top-level module is named after the console itself (`nes`,
`sms`, `tg16`, ...) and lives at `<console>/hdl/<console>.sv`. Board-specific
pin-level top wrappers (e.g. `basys2_top.sv`) and synthesis projects live per
target under `iadtm_fpga/xilinx/<board>/<console>/`, and pull these sources in
by path.
