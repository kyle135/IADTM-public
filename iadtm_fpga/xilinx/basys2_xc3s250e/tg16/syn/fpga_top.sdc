create_clock -name i_clk -period 20.000 [get_ports {i_clk}]
derive_pll_clocks
derive_clock_uncertainty

set_false_path -from [get_ports {i_rst_n i_ckey[*]}]
set_false_path -to [get_ports {o_leds[*] o_dig[*] o_seg[*] o_beep o_vga_*}]
set_false_path -from [get_clocks {i_clk}] \
	-to [get_clocks {*u_tg16_pll*|clk[0]}]
set_false_path -from [get_clocks {*u_tg16_pll*|clk[0]}] \
	-to [get_clocks {i_clk}]
