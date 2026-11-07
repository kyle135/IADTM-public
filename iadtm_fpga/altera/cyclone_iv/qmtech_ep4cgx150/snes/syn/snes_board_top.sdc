# 50 MHz in; the PLL makes the 21.477 MHz master clock, the only clock inside.
set_time_format -unit ns -decimal_places 3
create_clock -name I_CLK -period 20.000 [get_ports {I_CLK}]
derive_pll_clocks
derive_clock_uncertainty
# The reset key is asynchronous to everything; slow outputs have no timing relationship to meet.
set_false_path -from [get_ports {I_RST_N}]
set_false_path -to [get_ports {O_LEDS[*] O_VGA_* O_AUDIO_* O_JOY_*}]
# Controller data is synchronised on arrival.
set_false_path -from [get_ports {I_JOY_D1_N I_JOY_D2_N}]
