create_clock -name i_clk -period 20.000 [get_ports {i_clk}]
create_generated_clock -name cpu_clk -source [get_ports {i_clk}] -divide_by 2 \
    [get_keepers {r_cpu_clk}]
derive_clock_uncertainty

set_false_path -from [get_ports {i_rstn i_ckey[*]}]
set_false_path -to [get_ports {o_leds[*] o_dig[*] o_seg[*]}]