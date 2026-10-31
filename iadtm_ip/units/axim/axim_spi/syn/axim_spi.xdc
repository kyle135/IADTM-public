#----------------------------------------------------------------------------------------
# axim_spi: Vivado constraints for `make xilinx_impl` (default AXI_CLK_IN_MHZ = 300)
#----------------------------------------------------------------------------------------
# One clock, at the default AXI_CLK_IN_MHZ. SCLK is a register output divided down
# from i_clk, not a clock, so there are no clock-domain crossings to constrain.
create_clock -name clk -period 3.333 [get_ports i_clk]
