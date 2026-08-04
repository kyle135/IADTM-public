create_clock -name i_clk -period 20.000 [get_ports {i_clk}]
derive_pll_clocks
derive_clock_uncertainty

set_false_path -from [get_ports {i_rstn i_ckey[*]}]
set_false_path -to [get_ports {o_leds[*] o_dig[*] o_seg[*]}]