# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# hit_sh2 alone, out of context, for `make sh2_fit` (Saturn Gate 1 fit and timing
# estimate). One clock at 57.27 MHz: twice the Saturn's SH-2 clock (28.6364 MHz), the
# low end of the fabric clocks SS_GATES.md plans (2-4x, with i_ce pacing the core).
# Every register is on it, so there are no clock-domain crossings.
#----------------------------------------------------------------------------------------
create_clock -name clk -period 17.461 [get_ports i_clk]
