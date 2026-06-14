create_clock -name clk -period 20.000 [get_ports {clk}]
create_generated_clock -name cpu_clk -source [get_ports {clk}] -divide_by 2 [get_keepers {r_cpu_clk_div}]
derive_clock_uncertainty

# These board-facing ports are asynchronous or used only for observation, so
# they should not keep the internal CPU design flagged as unconstrained.
set_false_path -from [get_ports {rst_n ckey[*] i2c_scl i2c_sda scl sda}]
set_false_path -to [get_ports {leds[*] dig[*] seg[*] i2c_scl i2c_sda scl sda uart_txd vga_hsync vga_vsync vga_r vga_g vga_b}]
