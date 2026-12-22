# Author: Kyle D. Gilsdorf
## ---------------------------------------------------------------------------
## SDC Timing Constraints — EP4CGX150DF27I7  (Cyclone IV GX)
## Project : IADTM  fpga_top
## Tool    : Quartus Prime 18.0 Standard Edition  (TimeQuest)
## ---------------------------------------------------------------------------

#*************************************************************
# Time Format
#*************************************************************
set_time_format -unit ns -decimal_places 3


#*************************************************************
# Input Clocks
#*************************************************************

# 50 MHz single-ended oscillator (Y1, dedicated clock input)
create_clock -name {clk_50m} -period 20.000 [get_ports {I_CLK}]


#*************************************************************
# Generated Clocks (derived by sys_pll)
#   clk[0]  100 MHz  (x2/1)
#   clk[1]   50 MHz  (x1/1)
#   clk[2]   25 MHz  (x1/2)  — main logic/CPU/SDRAM clock
#*************************************************************

derive_pll_clocks
derive_clock_uncertainty


#*************************************************************
# Clock Groups  (asynchronous reset source)
#*************************************************************

# w_pll_locked is asynchronous — cut recovery/removal into reset
# shift-register flops in all three PLL-derived domains.
set_false_path -from [get_pins -hierarchical {*|locked}] \
               -to   [get_registers {r_rst_n_sr_100mhz[*] r_rst_n_sr_50mhz[*] r_rst_n_sr_25mhz[*]}]

# I_RST_N is an asynchronous push-button — cut its path into the PLL areset.
set_false_path -from [get_ports {I_RST_N}]

# The 100 MHz and 50 MHz clock domains drive only reset shift registers whose
# outputs (w_rst_n_100mhz / w_rst_n_50mhz) are currently unused downstream.
# Cut cross-domain paths from those domains into the 25 MHz logic domain so
# TimeQuest does not flag the unrelated reset-propagation wires as violations.
set_false_path -from [get_clocks {*|pll1|clk\[0\]}] \
               -to   [get_clocks {*|pll1|clk\[2\]}]
set_false_path -from [get_clocks {*|pll1|clk\[1\]}] \
               -to   [get_clocks {*|pll1|clk\[2\]}]
set_false_path -from [get_clocks {*|pll1|clk\[2\]}] \
               -to   [get_clocks {*|pll1|clk\[0\]}]
set_false_path -from [get_clocks {*|pll1|clk\[2\]}] \
               -to   [get_clocks {*|pll1|clk\[1\]}]


#*************************************************************
# False Paths — Async I/O
#*************************************************************

# User LEDs are output-only status signals — no timing requirement.
set_false_path -to [get_ports {O_LEDS[*]}]

# PS/2 clocks are low-speed open-drain lines — no timing requirement.
set_false_path -from [get_ports {I_PS2_KBD_CLK}]
set_false_path -from [get_ports {I_PS2_MOUSE_CLK}]


#*************************************************************
# Multi-cycle paths
#*************************************************************

# CP1 floating-point arithmetic is multi-cycle: coprocessor_1 holds an ADD, SUB, MUL,
# DIV, SQRT or conversion in EX for FPU_LATENCY = 25 clocks while its combinational
# datapath settles, and captures the result and flags on the last one. Only paths
# through that arithmetic's outputs (the nets coprocessor_1 marks FP_KEEP) get 25
# clocks. Everything else stays single-cycle: loads and stores, MTC1/MFC1, MOV/NEG/ABS
# and C.cond. Do not name the registers the paths start at (they also feed the
# single-cycle ones) or the cells inside the FP units (synthesis shares some of them
# with the compare). Update the numbers if FPU_LATENCY changes.
set cp1_fp_pins [get_pins -nowarn -compatibility_mode {__none__}]
foreach n {
    fp_result fp_overflow fp_underflow fp_invalid fp_div_by_zero fp_inexact
    fp_sqrt_result fp_sqrt_invalid fp_sqrt_inexact
    fp_cvt_ws_result fp_cvt_ws_invalid fp_cvt_ws_inexact
    fp_cvt_sw_result fp_cvt_sw_inexact
} {
    set p [get_pins -nowarn -compatibility_mode "*u_coprocessor_1|${n}*|combout"]
    if {[get_collection_size $p] == 0} {
        post_message -type critical_warning "fpga_top.sdc: no pins for coprocessor_1 $n; its paths are timed as single-cycle"
    }
    set cp1_fp_pins [add_to_collection $cp1_fp_pins $p]
}
set_multicycle_path -setup 25 -through $cp1_fp_pins
set_multicycle_path -hold  24 -through $cp1_fp_pins


#*************************************************************
# JTAG (HW-017)
#*************************************************************

# The USB-Blaster TCK clocks the SLD hub and the mips32_1x4_debug scan register
# (virtual JTAG node 0). Commands reach the 25 MHz domain through a toggle
# synchronizer and the status is static while it is captured, so TCK is
# asynchronous to every PLL clock.
create_clock -name altera_reserved_tck -period 100.000 [get_ports {altera_reserved_tck}]
set_clock_groups -asynchronous -group [get_clocks {altera_reserved_tck}]


#*************************************************************
# I/O Timing  (set when PCB trace delays are known)
#*************************************************************

# set_input_delay  -clock {clk_50m} -max 2.0 [get_ports {...}]
# set_output_delay -clock {clk_50m} -max 2.0 [get_ports {...}]
