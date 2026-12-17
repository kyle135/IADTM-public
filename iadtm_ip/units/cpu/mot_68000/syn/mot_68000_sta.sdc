# Author: Kyle D. Gilsdorf
# Gate 11 timing constraints for OpenSTA (OSU018); syn/mot_68000_ml505.ucf is the
# ISE equivalent.
#
# i_clk runs at twice the CPU clock (one bus state per period). The target is the
# fastest MC68000 speed grade, 16.67 MHz, so i_clk is 33.33 MHz: 30 ns.
create_clock -name core_clk -period 30.000 [get_ports i_clk]

# /RESET is asynchronous; its recovery and removal are a layout-stage check.
set_false_path -from [get_ports i_rst_n]

# The bus is synchronous to i_clk (Gate 9: inputs are sampled directly; the board
# wrapper synchronises truly asynchronous sources). No external delay is budgeted,
# so every path through the core, pin to pin included, is timed against one period.
set_input_delay  0.000 -clock core_clk [get_ports {i_dtack_n i_ipl_n[*] i_berr_n t_halt_n i_br_n i_bgack_n i_vpa_n t_dat[*]}]
set_output_delay 0.000 -clock core_clk [all_outputs]
