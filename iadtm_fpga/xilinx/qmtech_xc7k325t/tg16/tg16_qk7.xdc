# Author: Kyle D. Gilsdorf
# The TurboDuo (hdl/tg16_qk7_top.sv), besides the constraints every console image has.
# The console's 21.47 MHz and the board's 25 MHz meet in the line scaler (console_scaler.xdc)
# and in these synchronisers.
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *r_in_s_reg[0]* || NAME =~ *r_port_err_s_reg[0]* }]
