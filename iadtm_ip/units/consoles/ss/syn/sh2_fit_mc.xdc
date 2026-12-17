# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# hit_sh2 out of context for `make sh2_pair_fit` (Saturn fit checkpoint 1, Gate 2 step
# 5): the fabric clock at 57.27 MHz, twice the Saturn's SH-2 clock (28.6364 MHz), with
# i_ce high at most every other clock. Every hit_sh2 register moves only on i_ce (but
# the synchronous reset and o_retire's debug pulse), so a path between two of them has
# two fabric clocks: a multicycle path of 2, its hold check left at the launch edge.
#----------------------------------------------------------------------------------------
create_clock -name clk -period 17.461 [get_ports i_clk]
set_multicycle_path 2 -setup -from [all_registers] -to [all_registers]
set_multicycle_path 1 -hold  -from [all_registers] -to [all_registers]
