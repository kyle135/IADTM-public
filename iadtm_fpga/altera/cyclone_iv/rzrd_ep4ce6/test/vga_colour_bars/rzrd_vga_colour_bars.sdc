# Author: Kyle D. Gilsdorf
create_clock -name clk_50 -period 20.000 [get_ports i_clk]
# 25 MHz pixel clock: r_pix_clk toggles on every clk_50 edge.
create_generated_clock -name pix_clk -source [get_ports i_clk] -divide_by 2 [get_keepers {r_pix_clk}]
derive_clock_uncertainty
# The monitor samples nothing synchronously; the key and LED are asynchronous.
set_false_path -to [get_ports {o_vga_* o_led_n}]
set_false_path -from [get_ports {i_rst_n}]
