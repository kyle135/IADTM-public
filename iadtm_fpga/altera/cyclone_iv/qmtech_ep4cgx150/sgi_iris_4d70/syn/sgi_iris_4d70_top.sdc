# Author: Kyle D. Gilsdorf
# 50 MHz in; the whole design runs on the PLL's 25 MHz c2.
set_time_format -unit ns -decimal_places 3
create_clock -name I_CLK -period 20.000 [get_ports {I_CLK}]
derive_pll_clocks
derive_clock_uncertainty

# KEY0 only resets the PLL, whose lock clears the reset shift register asynchronously; the
# design's reset is that register's last bit, an ordinary synchronous path.
set_false_path -from [get_ports {I_RST_N}]
set_false_path -to [get_pins -compatibility_mode {*r_rst_sr*|clrn}]
# Slow outputs, and serial inputs that are synchronised on arrival.
set_false_path -to [get_ports {O_LEDS[*] O_UART_TXD O_UART1_TXD O_UART1_GND}]
set_false_path -from [get_ports {I_UART_RXD I_UART1_RXD}]

# SDRAM: its clock is the 25 MHz inverted, so commands change half a period before the SDRAM
# latches them and read data is captured half a period after the edge that drives it.
# W9825G6KH-6: setup 1.5 ns, hold 0.8 ns, data valid 6 ns after its clock, held 3 ns; the
# board's traces are short and taken as 0.5 ns either way.
create_generated_clock -name sd_clk -source [get_pins {u_pll|altpll_component|auto_generated|pll1|clk[2]}] \
    -invert [get_ports {O_SD_CLK}]
set sd_out [get_ports {O_SD_A[*] O_SD_BS[*] O_SD_CS_N O_SD_RAS_N O_SD_CAS_N O_SD_WE_N O_SD_CKE O_SD_LDQM O_SD_UDQM T_SD_DQ[*]}]
set_output_delay -clock sd_clk -max  2.0 $sd_out
set_output_delay -clock sd_clk -min -1.3 $sd_out
set_input_delay  -clock sd_clk -max  6.5 [get_ports {T_SD_DQ[*]}]
set_input_delay  -clock sd_clk -min  2.5 [get_ports {T_SD_DQ[*]}]

# microSD at 6.25 MHz: 80 ns (two clocks) from each edge of its clock to the next. Outputs and
# MISO each get half a clock beyond the PLL's edge, so the card keeps over 40 ns.
set_max_delay -to   [get_ports {O_CARD_CS_N O_CARD_CLK O_CARD_MOSI}] 20.0
set_min_delay -to   [get_ports {O_CARD_CS_N O_CARD_CLK O_CARD_MOSI}] -10.0
set_max_delay -from [get_ports {I_CARD_MISO}] 20.0
set_min_delay -from [get_ports {I_CARD_MISO}] -10.0

# coprocessor_1 holds an FP arithmetic operation in EX, operands stable, for FPU_LATENCY = 25
# clocks, and uses the result only when fp_done: the exception of the unit's sw/quartus_fit.sh
set fp [get_pins -compatibility_mode {
    *|coprocessor_1:*|fp_result|combout *|coprocessor_1:*|fp_result[*]|combout
    *|coprocessor_1:*|fp_overflow|combout *|coprocessor_1:*|fp_overflow[*]|combout
    *|coprocessor_1:*|fp_underflow|combout *|coprocessor_1:*|fp_underflow[*]|combout
    *|coprocessor_1:*|fp_invalid|combout *|coprocessor_1:*|fp_invalid[*]|combout
    *|coprocessor_1:*|fp_div_by_zero|combout *|coprocessor_1:*|fp_div_by_zero[*]|combout
    *|coprocessor_1:*|fp_inexact|combout *|coprocessor_1:*|fp_inexact[*]|combout
    *|coprocessor_1:*|fp_sqrt_result|combout *|coprocessor_1:*|fp_sqrt_result[*]|combout
    *|coprocessor_1:*|fp_sqrt_invalid|combout *|coprocessor_1:*|fp_sqrt_invalid[*]|combout
    *|coprocessor_1:*|fp_sqrt_inexact|combout *|coprocessor_1:*|fp_sqrt_inexact[*]|combout
    *|coprocessor_1:*|fp_cvt_ws_result|combout *|coprocessor_1:*|fp_cvt_ws_result[*]|combout
    *|coprocessor_1:*|fp_cvt_ws_invalid|combout *|coprocessor_1:*|fp_cvt_ws_invalid[*]|combout
    *|coprocessor_1:*|fp_cvt_ws_inexact|combout *|coprocessor_1:*|fp_cvt_ws_inexact[*]|combout
    *|coprocessor_1:*|fp_cvt_sw_result|combout *|coprocessor_1:*|fp_cvt_sw_result[*]|combout
    *|coprocessor_1:*|fp_cvt_sw_inexact|combout *|coprocessor_1:*|fp_cvt_sw_inexact[*]|combout
    *|coprocessor_1:*|fp_result_d|combout *|coprocessor_1:*|fp_result_d[*]|combout
    *|coprocessor_1:*|fp_overflow_d|combout *|coprocessor_1:*|fp_overflow_d[*]|combout
    *|coprocessor_1:*|fp_underflow_d|combout *|coprocessor_1:*|fp_underflow_d[*]|combout
    *|coprocessor_1:*|fp_invalid_d|combout *|coprocessor_1:*|fp_invalid_d[*]|combout
    *|coprocessor_1:*|fp_div_by_zero_d|combout *|coprocessor_1:*|fp_div_by_zero_d[*]|combout
    *|coprocessor_1:*|fp_inexact_d|combout *|coprocessor_1:*|fp_inexact_d[*]|combout
    *|coprocessor_1:*|fp_cvt_ds_result|combout *|coprocessor_1:*|fp_cvt_ds_result[*]|combout
    *|coprocessor_1:*|fp_cvt_dw_result|combout *|coprocessor_1:*|fp_cvt_dw_result[*]|combout
    *|coprocessor_1:*|fp_cvt_ds_invalid|combout *|coprocessor_1:*|fp_cvt_ds_invalid[*]|combout
    *|coprocessor_1:*|fp_cvt_sd_result|combout *|coprocessor_1:*|fp_cvt_sd_result[*]|combout
    *|coprocessor_1:*|fp_cvt_wd_result|combout *|coprocessor_1:*|fp_cvt_wd_result[*]|combout
    *|coprocessor_1:*|fp_cvt_sd_invalid|combout *|coprocessor_1:*|fp_cvt_sd_invalid[*]|combout
    *|coprocessor_1:*|fp_cvt_sd_overflow|combout *|coprocessor_1:*|fp_cvt_sd_overflow[*]|combout
    *|coprocessor_1:*|fp_cvt_sd_underflow|combout *|coprocessor_1:*|fp_cvt_sd_underflow[*]|combout
    *|coprocessor_1:*|fp_cvt_sd_inexact|combout *|coprocessor_1:*|fp_cvt_sd_inexact[*]|combout
    *|coprocessor_1:*|fp_cvt_wd_invalid|combout *|coprocessor_1:*|fp_cvt_wd_invalid[*]|combout
    *|coprocessor_1:*|fp_cvt_wd_inexact|combout *|coprocessor_1:*|fp_cvt_wd_inexact[*]|combout
}]
if {[get_collection_size $fp] < 200} { error "FP arithmetic outputs not found: the multicycle constraint would be missing" }
set_multicycle_path -setup 25 -through $fp
set_multicycle_path -hold  24 -through $fp
