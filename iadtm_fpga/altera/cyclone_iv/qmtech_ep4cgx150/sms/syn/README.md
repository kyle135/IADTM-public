# SMS Basys 2 ISE Project Files

`basys2.prj` and `basys2.xst` are ISE project files for the Digilent Basys 2
(`XC3S250E-4CPG132`, top entity `basys2_top` in `../hdl/basys2_top.sv`). No
target in `../Makefile` runs them, and the Basys 2 installed is an XC3S100E,
which the SMS overfills (`VER-003`).

The SMS has no board build yet (`HW-035`).

The SMS simulation targets are in `../Makefile` (`make help`), for example
`make verilator_sim_map` (`iadtm_ip/units/consoles/sms/hvl/sms_cpu_map_tb.sv`).
