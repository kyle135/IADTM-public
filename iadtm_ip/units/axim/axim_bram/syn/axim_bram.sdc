# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# axim_bram: Quartus constraints for `make altera_impl` (default A = 32, D = 32, DEPTH = 4096)
#----------------------------------------------------------------------------------------
# One clock; every register and the block RAM ports are on it, so there are no
# clock-domain crossings to constrain.
create_clock -name clk -period 6.667 [get_ports {i_clk}]
derive_clock_uncertainty
