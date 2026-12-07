# RZRD EP4CE6 Quartus Project

`fpga_top.qpf`, `fpga_top.qsf` and `fpga_top.sdc` are the Quartus 18.0 project for
the RZRD EP4CE6 board image (`EP4CE6E22C8`, top entity `fpga_top` in
`../hdl/fpga_top.sv`): the 6502 EhBASIC computer described in the
[board README](../README.md). Build it from the board directory with the targets
listed there.

The EP4CE6 is too small for the consoles. The NES bring-up scaffold once described
here, and the copy of the NES smoke ROM kept in this directory, were removed on
2026-12-06; the NES and SMS run on other boards (see
[`iadtm_ip/units/consoles/CATEGORY.md`](../../../../../iadtm_ip/units/consoles/CATEGORY.md)).
