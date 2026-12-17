# Author: Kyle D. Gilsdorf
create_clock [get_ports i_clk] -name core_clk -period 139.665

# External control inputs are not phase-related to i_clk.
set_false_path -from [get_ports i_rst_n]
set_false_path -from [get_ports i_irq1_n]
set_false_path -from [get_ports i_irq2_n]
set_false_path -from [get_ports i_nmi_n]
set_false_path -from [get_ports i_rdy]