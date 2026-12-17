# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# sha256_hmac: Quartus constraints for `make altera_impl` (the data buses and the digest
# are virtual pins: the top has 337 ports, more than the device has pins)
#----------------------------------------------------------------------------------------
# One clock; every register is on it, so there are no clock-domain crossings.
create_clock -name clk -period 10.000 [get_ports {i_clk}]
derive_clock_uncertainty
