# Author: Kyle D. Gilsdorf
create_clock [get_ports i_clk] -name core_clk -period 10.000
set_input_delay 0.0 -clock core_clk [all_inputs -no_clocks]
set_output_delay 0.0 -clock core_clk [all_outputs]

# Asynchronous control inputs are not phase-related to i_clk.
# Exclude them from synchronous setup/hold closure reporting.
set_false_path -from [get_ports i_rst_n]
set_false_path -from [get_ports i_irq_n]
set_false_path -from [get_ports i_nmi_n]
set_false_path -from [get_ports i_so_n]
set_false_path -from [get_ports i_ready_n]