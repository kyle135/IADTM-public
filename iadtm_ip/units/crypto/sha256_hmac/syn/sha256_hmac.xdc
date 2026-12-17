# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# sha256_hmac: Vivado constraints for `make xilinx_impl` (run out of context: the top has
# 337 ports, more than the package has pins)
#----------------------------------------------------------------------------------------
# One clock; every register is on it, so there are no clock-domain crossings.
create_clock -name clk -period 10.000 [get_ports i_clk]
