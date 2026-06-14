create_clock -name i_clk -period 20.000 [get_ports {i_clk}]
create_generated_clock -name cpu_clk -source [get_ports {i_clk}] -divide_by 2 [get_keepers {r_cpu_clk_div}]
derive_clock_uncertainty

# These board-facing ports are asynchronous or used only for observation, so
# they should not keep the internal CPU design flagged as unconstrained.
set_false_path -from [get_ports {i_rstn i_ckey[*] t_i2c_scl t_i2c_sda t_scl t_sda}]
set_false_path -to [get_ports {o_leds[*] o_dig[*] o_seg[*] t_i2c_scl t_i2c_sda t_scl t_sda o_uart_txd o_vga_hsync o_vga_vsync o_vga_r o_vga_g o_vga_b}]
