# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# axim_spi: Vivado constraints for `make xilinx_impl` (default AXI_CLK_IN_MHZ = 200)
#----------------------------------------------------------------------------------------
# One clock, at the default AXI_CLK_IN_MHZ. SCLK is a register output divided down
# from i_clk, not a clock, so there are no clock-domain crossings to constrain.
create_clock -name clk -period 5.000 [get_ports i_clk]
