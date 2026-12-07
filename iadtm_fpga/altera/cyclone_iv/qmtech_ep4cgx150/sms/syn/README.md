# SMS Basys 2 ISE Project Files

`basys2.prj` and `basys2.xst` are ISE project files for the Digilent Basys 2
(`XC3S250E-4CPG132`, top entity `basys2_top` in `../hdl/basys2_top.sv`). No
target in `../Makefile` runs them, and the Basys 2 installed is an XC3S100E,
which the SMS overfills (`VER-003`).

The RZRD EP4CE6 Quartus project that used to live here (`fpga_top.qpf`,
`fpga_top.qsf`, `fpga_top.sdc`, top entity `sms`) was removed on 2026-12-06:
the EP4CE6 is too small for the consoles. The SMS runs on the
[ML505](../../../../../xilinx/ml505_xc5vlx50t/sms/README.md).

The SMS simulation targets are in `../Makefile` (`make help`), for example
`make verilator_sim_map` (`iadtm_ip/units/consoles/sms/hvl/sms_cpu_map_tb.sv`).
