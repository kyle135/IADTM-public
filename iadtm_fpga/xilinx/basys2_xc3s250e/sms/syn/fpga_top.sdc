create_clock -name i_clk -period 20.000 [get_ports {i_clk}]
create_generated_clock -name cpu_clk -source [get_ports {i_clk}] -divide_by 14 [get_keepers {r_cpu_clk}]
derive_clock_uncertainty

# Board-facing asynchronous controls and observation paths.
set_false_path -from [get_ports {i_rst_n i_ckey[*] t_i2c_scl t_i2c_sda t_scl t_sda}]
set_false_path -to [get_ports {o_leds[*] o_dig[*] o_seg[*] t_i2c_scl t_i2c_sda t_scl t_sda}]
