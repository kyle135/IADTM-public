# Author: Kyle D. Gilsdorf
# hdl/qk7_line_scaler.sv, for the console images that have one: a line's width stands still for
# a line before it is fetched, and the frame's toggle goes into a synchroniser. The width has no
# -to: Vivado may move the register that takes it (r_w) into a DSP, under another name.
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_scaler/r_start_s_reg[0]* }]
set_max_delay -datapath_only 40.000 -from [get_cells -hierarchical -filter { NAME =~ *u_scaler/r_width_reg* }]
