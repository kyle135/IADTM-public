# Author: Kyle D. Gilsdorf
# 50 MHz in; the PLL makes the 21.477 MHz master clock and twice that for the SDRAM engine,
# in phase, so paths between them are ordinary synchronous ones.
set_time_format -unit ns -decimal_places 3
create_clock -name I_CLK -period 20.000 [get_ports {I_CLK}]
derive_pll_clocks
derive_clock_uncertainty
# The reset key is asynchronous to everything; slow outputs have no timing relationship to meet.
set_false_path -from [get_ports {I_RST_N}]
set_false_path -to [get_ports {O_LEDS[*] O_VGA_* O_AUDIO_* O_JOY_*}]
# Controller data is synchronised on arrival.
set_false_path -from [get_ports {I_JOY_D1_N I_JOY_D2_N}]
# The UART is synchronised on arrival and slow on the way out.
set_false_path -from [get_ports {I_UART_RXD}]
set_false_path -to [get_ports {O_UART_TXD O_UART_GND}]

# SDRAM: its clock is the 2x clock inverted, so commands change half a period before the SDRAM
# latches them and read data (CAS latency 2) is captured on the 2x edge after it is driven.
# W9825G6KH-6: setup 1.5 ns, hold 0.8 ns, data valid 6 ns after its clock, held 3 ns; the
# board's traces are short and taken as 0.5 ns either way.
create_generated_clock -name sd_clk -source [get_pins {u_pll|altpll_component|auto_generated|pll1|clk[1]}] \
    -invert [get_ports {O_SD_CLK}]
set_output_delay -clock sd_clk -max  2.0 [get_ports {O_SD_A[*] O_SD_BS[*] O_SD_CS_N O_SD_RAS_N O_SD_CAS_N O_SD_WE_N O_SD_CKE O_SD_LDQM O_SD_UDQM T_SD_DQ[*]}]
set_output_delay -clock sd_clk -min -1.3 [get_ports {O_SD_A[*] O_SD_BS[*] O_SD_CS_N O_SD_RAS_N O_SD_CAS_N O_SD_WE_N O_SD_CKE O_SD_LDQM O_SD_UDQM T_SD_DQ[*]}]
set_input_delay  -clock sd_clk -max  6.5 [get_ports {T_SD_DQ[*]}]
set_input_delay  -clock sd_clk -min  2.5 [get_ports {T_SD_DQ[*]}]
