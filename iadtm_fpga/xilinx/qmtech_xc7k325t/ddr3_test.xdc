# Author: Kyle D. Gilsdorf
# DDR3 test image (hdl/ddr3_test_top.sv): what it needs besides qmtech_xc7k325t.xdc. The DDR3
# pins, their I/O standards, the internal VREF and the controller's own timing come with the
# generated controller (mig/ddr3_mig.prj).

## The status register's JTAG clock (up to 30 MHz) meets the controller's clock only in
## qk7_jtag_status, which holds the register still during a scan.
create_clock -period 33.333 -name jtag_drck [get_pins { u_jtag_status/u_bscan/DRCK }]
set_clock_groups -asynchronous -group [get_clocks { jtag_drck }]

## Between the 25 MHz and the controller's clocks there are only single bits into two-flop
## synchronisers, and the controller's reset, which it synchronises itself.
set_false_path -to   [get_cells { r_calib_sync_reg[0] r_passed_sync_reg[0] r_failed_sync_reg[0] r_sw3_sync_reg[0] }]
set_false_path -from [get_cells { r_mig_rst_n_reg }]
