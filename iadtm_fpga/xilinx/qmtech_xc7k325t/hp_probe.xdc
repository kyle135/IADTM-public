# Author: Kyle D. Gilsdorf
# Latency image (hdl/hp_probe_top.sv): what it needs besides qmtech_xc7k325t.xdc and
# ddr3_port.xdc. Between its 25 MHz and the port's clock there are only single bits into
# two-flop synchronisers, and the controller's reset, which it synchronises itself.
set_false_path -to   [get_cells { r_calib_sync_reg[0] r_done_sync_reg[0] r_failed_sync_reg[0] }]
set_false_path -from [get_cells { r_mig_rst_n_reg }]
