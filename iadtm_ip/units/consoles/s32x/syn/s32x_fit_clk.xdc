
# SH2_CLK: the SH-2s on their own clock, 3/7 of the master clock, every path one clock
create_clock -name clk_sh2 -period 43.456 [get_ports i_clk_sh2_p]
