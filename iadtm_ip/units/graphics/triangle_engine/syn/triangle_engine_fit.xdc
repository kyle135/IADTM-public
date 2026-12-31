# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# triangle_engine_fit: Vivado constraints for a timing build of the triangle engine
#----------------------------------------------------------------------------------------
# The clock that the specification's budget counts on, 100 MHz. Everything is on it. For another
# speed change the period, in ns.
create_clock -name clk -period 10.000 [get_ports i_clk]

# Two slow inputs and a parity bit: their pins say nothing about the engine
set_false_path -from [get_ports {i_rst_n i_ser}]
set_false_path -to   [get_ports o_ser]

# No pins are placed, since this never becomes a bitstream. Vivado picks them.
